"""Shared read-only reports for git worktree-status and git branch-status."""

import json
import re
import shutil
import subprocess
from collections import defaultdict
from urllib.parse import urlsplit

from spellbook import error, log_warn, worktrees


# Include the head repository so that two forks can use the same branch name.
PULL_REQUESTS = """
query($owner: String!, $name: String!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    pullRequests(first: 50, after: $endCursor, orderBy: {field: UPDATED_AT, direction: DESC} STATES) {
      pageInfo { hasNextPage endCursor }
      nodes {
        number title state isDraft headRefName baseRefName reviewDecision
        headRepository { nameWithOwner }
        commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
      }
    }
  }
}
"""
DASH = "—"


def git(*args):
    return subprocess.run(
        ["git", "--no-optional-locks", *args],
        capture_output=True, text=True, errors="surrogateescape",
    )


def refs():
    fields = (
        "%(refname)", "%(symref)", "%(upstream:short)",
        "%(upstream:track,nobracket)", "%(upstream:remotename)",
        "%(push:remotename)", "%(push:remoteref)",
    )
    result = git("for-each-ref", "--format=" + "%09".join(fields), "refs/heads", "refs/remotes")
    if result.returncode:
        error(result.stderr.strip())

    local = {}
    remote = []
    for line in result.stdout.split("\n"):
        if not line:
            continue
        ref, symbolic, upstream, commits, fetch_remote, push_remote, push_ref = line.split("\t")
        if ref.startswith("refs/heads/"):
            local[ref.removeprefix("refs/heads/")] = (
                upstream, commits, push_remote or fetch_remote, push_ref.removeprefix("refs/heads/"),
            )
        elif not symbolic:
            remote.append(ref.removeprefix("refs/remotes/"))
    return local, remote


def github_repo(remote):
    result = git("remote", "get-url", remote)
    if result.returncode:
        return None

    url = result.stdout.strip()
    url = re.sub(r"^(?:[^@/]+@)?(github\.com):", r"ssh://\1/", url)
    try:
        parsed = urlsplit(url)
    except ValueError:
        return None
    if parsed.hostname not in {"github.com", "ssh.github.com"}:
        return None
    repo = parsed.path.strip("/").removesuffix(".git")
    if re.fullmatch(r"[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+", repo):
        return repo
    return None


def pull_requests(repo, include_closed):
    if not shutil.which("gh"):
        log_warn("Install and authenticate gh to show GitHub pull requests.")
        return None

    owner, name = repo.split("/")
    states = "" if include_closed else ", states: [OPEN]"
    try:
        result = subprocess.run(
            ["gh", "api", "graphql", "--hostname", "github.com", "--paginate", "--slurp",
             "-f", f"query={PULL_REQUESTS.replace('STATES', states)}",
             "-f", f"owner={owner}", "-f", f"name={name}"],
            capture_output=True, text=True, timeout=30,
        )
        if result.returncode:
            log_warn(f"Could not load pull requests for {repo}. {result.stderr.strip()}")
            return None
        pages = json.loads(result.stdout)
        return [
            pr for page in pages
            for pr in page["data"]["repository"]["pullRequests"]["nodes"]
        ]
    except (subprocess.TimeoutExpired, OSError, ValueError, KeyError, TypeError):
        log_warn(f"Could not load pull requests for {repo}.")
        return None


def worktree_status(path, branch):
    result = git("-C", path, "status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all")
    if result.returncode:
        bare = git("-C", path, "rev-parse", "--is-bare-repository")
        if bare.stdout.strip() == "true":
            return "(bare)", DASH
        return branch or "(detached HEAD)", "unavailable"

    name = branch
    changes = 0
    records = iter(result.stdout.split("\0"))
    for record in records:
        if record.startswith("# branch.oid ") and branch is None:
            name = f"(detached {record.split()[-1][:7]})"
        elif record.startswith(("1 ", "2 ", "u ", "? ")):
            changes += 1
            if record.startswith("2 "):
                next(records)  # A rename's old name occupies its own NUL-delimited record.
    return name or "(detached HEAD)", str(changes) if changes else "clean"


def pr_state(pr):
    if pr["state"] == "OPEN" and pr["isDraft"]:
        return "draft"
    return pr["state"].lower()


def table(headers, rows):
    # Paths and PR titles may contain characters that affect terminal layout.
    def printable(value):
        return "".join(char if char.isprintable() else repr(char)[1:-1] for char in value)

    rows = [headers, *(tuple(printable(value) for value in row) for row in rows)]
    widths = [max(map(len, column)) for column in zip(*rows)]
    for row in rows:
        print("  ".join(value.ljust(width) for value, width in zip(row, widths)).rstrip())


def show_status(args, all_branches=False):
    checked_out = worktrees()
    local, remote = refs()
    target = args["--remote"]
    repos = {}
    pulls = None
    if not args["--no-prs"]:
        repos = {
            name: github_repo(name)
            for name in git("remote").stdout.splitlines()
        }
        if repos.get(target):
            pulls = pull_requests(repos[target], args["--all-prs"])

    by_head = defaultdict(list)
    for pr in pulls or []:
        if pr["headRepository"]:
            key = pr["headRepository"]["nameWithOwner"].lower(), pr["headRefName"]
            by_head[key].append(f"#{pr['number']} {pr_state(pr)}")

    def labels(remote_name, branch):
        repo = repos.get(remote_name) or ""
        return ", ".join(by_head.get((repo.lower(), branch), [])) or DASH

    def local_row(branch, path=None):
        name, files = worktree_status(path, branch) if path else (branch, DASH)
        upstream, commits, remote_name, push_branch = local.get(branch, ("", "", "", ""))
        remote_name = remote_name or ("origin" if "origin" in repos else target)
        tracking = commits or ("even" if upstream else "no upstream")
        return (
            name, files, upstream or DASH, tracking if branch else DASH,
            labels(remote_name, push_branch or branch), path or DASH,
        )

    rows = [local_row(branch, path) for path, branch in checked_out]
    if all_branches:
        attached = {branch for _, branch in checked_out}
        rows.extend(local_row(branch) for branch in local if branch not in attached)

        upstreams = {upstream for upstream, *_ in local.values()}
        remote_names = sorted(repos, key=len, reverse=True)
        for ref in remote:
            if ref in upstreams:
                continue  # The upstream column already shows this ref.
            remote_name = next(
                (name for name in remote_names if ref.startswith(name + "/")),
                "",
            )
            head = ref.removeprefix(remote_name + "/")
            rows.append((ref, DASH, DASH, DASH, labels(remote_name, head), DASH))

    table(("BRANCH", "FILES", "UPSTREAM", "COMMITS", "PR", "WORKTREE"), rows)
    if all_branches and pulls:
        print()
        table(("PR", "HEAD", "BASE", "STATE", "REVIEW", "CHECKS", "TITLE"), [
            (
                f"#{pr['number']}",
                f"{(pr['headRepository'] or {}).get('nameWithOwner', '(unavailable)')}:{pr['headRefName']}",
                pr["baseRefName"], pr_state(pr),
                (pr["reviewDecision"] or DASH).lower().replace("_", " "),
                check_state(pr), pr["title"],
            )
            for pr in pulls
        ])


def check_state(pr):
    commits = pr["commits"]["nodes"]
    if commits:
        rollup = commits[0]["commit"]["statusCheckRollup"]
        if rollup:
            return rollup["state"].lower().replace("_", " ")
    return DASH
