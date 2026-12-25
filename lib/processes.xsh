"""
What pscpu, psmem, psdisk and psnet share: a list of the running processes, added up
by app, and the table of the biggest ones.

A spell loads it the same way as spellbook:

    from processes import print_top
"""

import ctypes
import os
import re
import sys
import time


# macOS: the system's own ps, by its full path. The ps that nix puts on PATH
# cannot read the memory of most processes. Its "comm" column is the full path
# of the program.
# Linux: "args" is the whole command line. Its first word is the program.
if sys.platform == "darwin":
    PS = ["/bin/ps", "-A", "-o", "pid=,user=,pcpu=,rss=,comm="]
else:
    PS = ["ps", "-A", "-o", "pid=,user=,pcpu=,rss=,args="]


def name_of(program):
    """The plain name of a program: 'firefox' for '/usr/lib/firefox/firefox'."""
    name = os.path.basename(program)
    # NixOS wraps programs and names them like ".firefox-wrapped".
    return re.sub(r"^\.(.+)-wrapped$", r"\1", name)

def app_of(program):
    """The app a program belongs to: 'Google Chrome' for each of Chrome's helpers."""
    inside_an_app = re.search(r"/([^/]+)\.app/", program)
    if inside_an_app:
        return inside_an_app.group(1)
    return name_of(program)

def per_second(used_so_far, seconds):
    """How fast each process uses something right now.

    used_so_far() gives, for each pid, a tuple of totals since the process
    started. Read it twice, a moment apart: the difference is what it used in
    between. A process that started in between counts as nothing yet.
    """
    before = used_so_far()
    time.sleep(seconds)
    after = used_so_far()
    return {
        pid: tuple((now - then) / seconds for now, then in zip(totals, before.get(pid, totals)))
        for pid, totals in after.items()
    }

def pids():
    return [int(pid) for pid in os.listdir("/proc") if pid.isdigit()]

def cpu_right_now(seconds=0.5):
    """Linux only: the share of one core each process used in the last half second.

    ps on Linux reports the average since a process started, which says
    little about now. /proc holds the CPU time used so far.
    """
    def cpu_time_used():
        used = {}
        for pid in pids():
            try:
                with open(f"/proc/{pid}/stat") as stat:
                    fields = stat.read().rsplit(")", 1)[1].split()
                used[pid] = (int(fields[11]) + int(fields[12]),)
            except (OSError, IndexError, ValueError):
                pass  # the process ended in the meantime
        return used

    ticks_per_second = os.sysconf("SC_CLK_TCK")
    return {
        pid: ticks / ticks_per_second * 100
        for pid, (ticks,) in per_second(cpu_time_used, seconds).items()
    }

def disk_used_on_linux():
    """Bytes each process read from and wrote to disk so far.

    Only your own processes, unless you are root: /proc keeps the rest closed.
    """
    used = {}
    for pid in pids():
        try:
            with open(f"/proc/{pid}/io") as io:
                counts = dict(line.split(":") for line in io.read().splitlines())
            used[pid] = (int(counts["read_bytes"]), int(counts["write_bytes"]))
        except (OSError, KeyError, ValueError):
            pass  # someone else's process, or it ended in the meantime
    return used

class RusageInfoV2(ctypes.Structure):
    """macOS: struct rusage_info_v2. It ends with the disk counts."""
    _fields_ = [("uuid", ctypes.c_uint8 * 16), ("other", ctypes.c_uint64 * 16),
                ("diskio_bytesread", ctypes.c_uint64), ("diskio_byteswritten", ctypes.c_uint64)]

def disk_used_on_macos():
    """Bytes each process read from and wrote to disk so far.

    Activity Monitor reads the same counts. Only your own processes, unless
    you are root: macOS refuses the rest.
    """
    libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
    RUSAGE_INFO_V2 = 2
    used = {}
    for line in $(/bin/ps -A -o pid=).split():
        info = RusageInfoV2()
        if libproc.proc_pid_rusage(int(line), RUSAGE_INFO_V2, ctypes.byref(info)) == 0:
            used[int(line)] = (info.diskio_bytesread, info.diskio_byteswritten)
    return used

def disk_right_now(seconds=1):
    """The bytes per second each process read from and wrote to disk in the last second."""
    used = disk_used_on_macos if sys.platform == "darwin" else disk_used_on_linux
    return per_second(used, seconds)

def processes(disk=False, network=None):
    """Every running process, as a dict with pid, user, cpu, mem (in KB), name and app.

    Only sample the CPU when we have no other rates to measure.
    """
    cpu = cpu_right_now() if sys.platform == "linux" and not disk and network is None else {}
    moved = disk_right_now() if disk else {}

    found = []
    for line in $(@(PS)).splitlines():
        fields = line.split(None, 4)
        if len(fields) < 5:
            continue
        pid, user, pcpu, mem, program = fields
        pid = int(pid)
        if pid == os.getpid():
            continue  # this spell itself is not interesting
        if sys.platform != "darwin":
            program = program.split()[0]

        read, write = moved.get(pid, (0, 0))
        received, sent = (network or {}).get(pid, (0, 0))
        found.append({
            "pid": pid,
            "user": user,
            "cpu": cpu.get(pid, float(pcpu)),
            "mem": int(mem),
            "read": read,
            "write": write,
            "disk": read + write,
            "received": received,
            "sent": sent,
            "net": received + sent,
            "name": name_of(program),
            "app": app_of(program),
        })
    return found

ADDED_UP = ("cpu", "mem", "read", "write", "disk", "received", "sent", "net")

def by_app(found):
    """One entry per app, with the CPU, memory and disk of its processes added up."""
    apps = {}
    for process in found:
        app = apps.setdefault(process["app"], {"app": process["app"], "count": 0, **dict.fromkeys(ADDED_UP, 0)})
        for column in ADDED_UP:
            app[column] += process[column]
        app["count"] += 1
    return list(apps.values())

def size(kilobytes):
    megabytes = kilobytes / 1024
    if megabytes >= 1000:
        return f"{megabytes / 1024:.1f} GB"
    return f"{megabytes:.0f} MB"

def speed(bytes_per_second):
    """'0 B/s', '640 KB/s', '12.5 MB/s'."""
    for unit in ("B", "KB"):
        if bytes_per_second < 1000:
            return f"{bytes_per_second:.0f} {unit}/s"
        bytes_per_second /= 1024
    if bytes_per_second < 1000:
        return f"{bytes_per_second:.1f} MB/s"
    return f"{bytes_per_second / 1024:.1f} GB/s"

# What each column shows: its head, its width, and how to print a row's value.
COLUMNS = {
    "cpu": ("CPU", 7, lambda row: f"{row['cpu']:.1f}%"),
    "mem": ("MEM", 7, lambda row: size(row["mem"])),
    "read": ("READ", 10, lambda row: speed(row["read"])),
    "received": ("RECEIVE", 10, lambda row: speed(row["received"])),
    "sent": ("SEND", 10, lambda row: speed(row["sent"])),
    "write": ("WRITE", 10, lambda row: speed(row["write"])),
}

# The columns each sort shows. The one the lines are sorted by comes first.
SHOWN = {
    "cpu": ("cpu", "mem"),
    "mem": ("mem", "cpu"),
    "disk": ("read", "write"),
    "net": ("received", "sent"),
}

def print_top(sort_by, count, per_process, network=None):
    """Print the count biggest apps, or processes, by CPU, memory, disk or network."""
    found = processes(disk=sort_by == "disk", network=network)
    rows = found if per_process else by_app(found)
    rows.sort(key=lambda row: row[sort_by], reverse=True)
    if sort_by in ("disk", "net"):
        rows = [row for row in rows if row[sort_by] > 0]

    columns = [COLUMNS[column] for column in SHOWN[sort_by]]
    heads = "  ".join(f"{head:>{width}}" for head, width, _ in columns)

    def numbers(row):
        return "  ".join(f"{shown(row):>{width}}" for _, width, shown in columns)

    if per_process:
        print(f"{heads}  {'PID':>6}  {'USER':<10}  NAME")
        for row in rows[:count]:
            print(f"{numbers(row)}  {row['pid']:>6}  {row['user'][:10]:<10}  {row['name']}")
    else:
        print(f"{heads}  {'PROCS':>5}  APP")
        for row in rows[:count]:
            print(f"{numbers(row)}  {row['count']:>5}  {row['app']}")

    if not rows and sort_by == "net":
        print("No traffic detected for visible processes in the last second.")
    elif not rows:
        print("No process you can see used the disk in the last second.")
