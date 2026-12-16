"""
Helpers shared by the xonsh spells: messages, the command line, prompts, git.

A spell loads the ones it uses with two lines near its top:

    sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "lib"))
    from spellbook import error, success, parse_args

A Git spell in lib/git/ adds the parent of its resolved directory.

The prompt helpers run gum, and parse_args needs docopt. Both come from the
nix-shell header of the spell.
"""

from docopt import docopt, DocoptExit
from pathlib import Path
from subprocess import CalledProcessError

import os
import sys


RED="\033[31m"
GREEN="\033[32m"
YELLOW="\033[33m"
BLUE="\033[34m"
RESET="\033[0m"


# --- Messages ----------------------------------------------------------------

def success(msg):
    print(f"{msg} {GREEN}✓{RESET}")

def failure(msg):
    """Say that a step went wrong, and carry on."""
    print(f"{msg} {RED}✗{RESET}", file=sys.stderr)

def error(msg):
    """Say what went wrong, and stop the spell."""
    failure(msg)
    sys.exit(1)

def log_warn(msg):
    print(f"{YELLOW}▲{RESET} {msg}", file=sys.stderr)

def log_info(msg):
    print(f"{BLUE}◆{RESET} {msg}")


# --- The command line --------------------------------------------------------

def parse_args(doc, file, version, argv=None):
    """
    Read the command line with docopt and return the arguments.

    doc is the docstring of the spell, file its __file__, and version a string
    such as "0.1.0". Pass argv when the spell reads only a part of sys.argv.
    """
    try:
        # Only the name, as you type it, not the path to the file.
        source = Path(file).resolve()
        program = os.path.basename(file)
        if source.parent.name == "git" and source.parent.parent.name == "lib":
            program = f"git-{source.name}"
        return docopt(doc.format(program=program), argv=argv, version=f"{program} v{version}")
    except DocoptExit as wrong_usage:
        # xonsh takes docopt's exit for a crash and prints a traceback hint
        # above the usage. A plain SystemExit prints only the usage.
        sys.exit(wrong_usage.code)


# --- Prompts and spinners ----------------------------------------------------
# gum fails when a prompt is cancelled with Esc or Ctrl-C. The spell then stops
# quietly, with the exit status of gum and no traceback.

def ask(*gum_args):
    """Run a gum prompt, such as ask("choose", "on", "off"), and return the answer."""
    try:
        return $(gum @(gum_args)).strip()
    except CalledProcessError as cancelled:
        sys.exit(cancelled.returncode)

def pick(lines, placeholder):
    """Let the user search a list of lines and pick one. Returns that line."""
    # The "--" keeps a line that starts with "-" from being read as an option.
    return ask("filter", "--placeholder", placeholder, "--", *lines)

def spin(title, argv):
    """Run argv behind a spinner. True when it worked. When it fails, gum shows its output."""
    return bool(![gum spin --align=right --title @(f"{title}...") --show-error -- @(argv)])

def step(title, argv):
    """Run argv behind a spinner, then say how it went. True when it worked."""
    worked = spin(title, argv)
    if worked:
        success(title)
    else:
        failure(title)
    return worked


# --- git ---------------------------------------------------------------------

def default_branch(remote="origin"):
    """The default branch of the remote: what its HEAD points at, or main, or master."""
    head = !(git symbolic-ref --short @(f"refs/remotes/{remote}/HEAD"))
    if head.returncode == 0:
        return head.out.strip().removeprefix(f"{remote}/")

    # A repo that was not cloned has no <remote>/HEAD. Look for the branch itself.
    for name in ("main", "master"):
        for ref in (f"refs/remotes/{remote}/{name}", f"refs/heads/{name}"):
            if !(git show-ref --verify --quiet @(ref)).returncode == 0:
                return name
    return "main"

def worktrees():
    """Each worktree of this repo, as (path, branch). The main one comes first.

    branch is None when the worktree has no branch checked out: a bare repo,
    or a detached HEAD. A worktree whose folder is gone is left out.
    """
    listing = !(git worktree list --porcelain -z)
    if listing.returncode != 0:
        print(listing.errors.strip(), file=sys.stderr)
        error("Could not list the worktrees")

    # Git separates fields with NULs and ends each worktree with an empty
    # field. This preserves paths that contain spaces or newlines.
    found = []
    for block in listing.out.split("\0\0"):
        fields = dict(field.partition(" ")[::2] for field in block.split("\0"))
        if "worktree" not in fields or "prunable" in fields:
            continue
        branch = fields.get("branch")
        found.append((fields["worktree"], branch.removeprefix("refs/heads/") if branch else None))
    return found

def rebase_and_push(branch, onto):
    """Rebase the branch that is checked out here onto another, push it, and say how it went.

    branch is only the name to show. A rebase that cannot finish is aborted,
    so the branch stays as it was.
    """
    title = f"Syncing {branch}"

    if not spin(title, ["git", "rebase", onto]):
        failure(f"Failed to rebase {branch} onto {onto}")
        step(f"Aborting rebase for {branch}", ["git", "rebase", "--abort"])
    elif not spin(title, ["git", "push", "--force-with-lease", "--force-if-includes"]):
        failure(f"Failed to push {branch}")
    else:
        success(title)
