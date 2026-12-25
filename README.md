# Collection of Spells :crystal_ball:

[![tests](https://github.com/nelsonmestevao/spells/actions/workflows/tests.yml/badge.svg)](https://github.com/nelsonmestevao/spells/actions/workflows/tests.yml)

This repository contains ordinary scripts for shell that I like to call spells.

## Setup

You need [nix](https://nixos.org/download). Then:

```sh
git clone https://github.com/nelsonmestevao/spells ~/.spells
```

```sh
# in ~/.zshrc
export SPELLS="$HOME/.spells"
source "$SPELLS/spells.init"
```

`spells.init` puts the spells on your `PATH`.

## How a spell works

A spell is one file. Its first lines say everything it needs:

```sh
#!/usr/bin/env nix-shell
#! nix-shell -I nixpkgs=https://github.com/NixOS/nixpkgs/archive/c6886d43ba48ee635b6fdd0959ce725b4d72efd2.tar.gz
#! nix-shell -p gum python313 python313Packages.xonsh python313Packages.docopt
#! nix-shell -i xonsh
```

- **Line 2** names one exact commit of nixpkgs. Every spell uses the same one,
  so a spell runs the same on every machine until that line changes.
- **Line 3** lists the packages the spell uses.
- **Line 4** names the program that runs the rest of the file.

So a spell needs nothing installed but nix.

A few tools cannot come from nix, such as `git` (kept from your system so it
uses your credentials) or `systemctl`. Spells that use one say so at the end
of their `--help`, under "Needs from your system".

### Shared helpers

`lib/spellbook.xsh` holds the code that xonsh spells would otherwise each
copy. A spell then holds only its own logic.

| Helper | What it does |
|---|---|
| `success`, `failure` | Print a line that ends in a green ✓ or a red ✗. |
| `error` | Print a line that ends in a red ✗, and stop the spell. |
| `log_info`, `log_warn` | Print a note, or a warning. |
| `reader_may_stop` | End quietly when the reader of a pipe stops early, as `head` does. |
| `parse_args` | Read the command line against the docstring of the spell. |
| `line_count` | Read the number given with `-n`. |
| `ask`, `pick` | Ask with gum. A cancelled prompt ends the spell quietly. |
| `spin` | Run a command behind a gum spinner. |
| `step` | The same, and then say whether it worked. |
| `default_branch` | Find the default branch of a git remote. |
| `worktrees` | List the git worktrees, each with its branch. |
| `rebase_and_push` | Rebase the current branch onto another and push it, behind a spinner. |

`spl new` writes a spell that imports a few of them. Add or drop names as
you need:

```python
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "lib"))
from spellbook import error, log_info, log_warn, parse_args, success
```

`lib/processes.xsh` holds what `pscpu`, `psmem`, `psdisk` and `psnet` share: the list
of running processes, and the table of the biggest ones.

`lib/spellbook.sh` does the same job for the bash spells:

| Helper | What it does |
|---|---|
| `help_section` | Print the title of a help section in bold capitals. |
| `to_clipboard` | Copy what comes in to the clipboard, with the tool this system has. |
| `default_branch` | Find the default branch of a git remote. |

A bash spell loads it with one line (a spell in `git/` goes up one folder
first):

```bash
source "$(dirname "${BASH_SOURCE[0]}")/lib/spellbook.sh"
```

A spell that loads one of these files needs the `lib` folder next to it. To
use it on another machine, clone this repo there. Every other spell is still
one file.

## Fast starts

Nix works out a spell's environment on every run. That takes about a second,
even when nothing changed.

`shims/nix-shell` fixes that. `spells.init` puts it first on your `PATH`, so it
runs in place of the real `nix-shell`. The first time it sees a header, it
lets the real one build the environment and remembers the result. After that
it starts the spell directly.

| Warm run on a Mac | Without | With |
|---|---|---|
| `cowecho hi` (bash) | 0.94s | 0.07s |
| `hexdiff --version` (xonsh) | 1.25s | 0.17s |

The spells do not depend on it. Take `shims` off your `PATH` and they still
run, just slower.

- Skip it for one run: `NIX_SHELL_CACHE=off some-spell`
- See the packages, age and size of each saved environment with `spl cache`.
- Start fresh with `spl cache --clear`. This clears the wrapper's saved
  environments for all scripts. The packages stay in the Nix store.
- It also speeds up any other script that starts with `#!/usr/bin/env nix-shell`.

The wrapper and `spl cache` use `NIX_SHELL_CACHE_DIR` if set, otherwise
`$XDG_CACHE_HOME/nix-shell-cache` or `~/.cache/nix-shell-cache`.

## Checking your setup

Run `spl doctor` after setup or a change to your shell. It checks spell
headers against the nixpkgs pin in `spl`, executable permissions, system
tools and which copy of each spell your PATH finds first. It exits with
status 1 if it finds problems. It can also warn about optional tools.
Use `spl warm` to check that Nix can build the environments.

## Network activity

```sh
psnet                     # top ten apps by combined receive and send rate
psnet -p -n 5             # five busiest processes
ports                     # listening TCP and bound, unconnected UDP sockets
ports 8000 --tcp          # who is listening here?
ports 8000 --stop         # pick one listener and confirm before sending TERM
```

`psnet` samples for one second. Linux uses `ss` and counts TCP connections
present in both samples, so it misses short connections and UDP. macOS
uses per-process totals from `nettop`. The system can hide other users'
processes from both spells.

## Old Git branches

```sh
git stale                    # branches and detached worktrees at least 30 days old
git stale release --days 14  # compare with release, starting at two weeks
```

Age comes from the last commit on each branch. The report shows whether
that commit is reachable from the base and whether its worktree has
uncommitted changes. A squash merge may still show up as unmerged.
The default base is the last fetched default branch of origin, with a
local branch as fallback. The report leaves branches and worktrees alone.

## Staying on the latest nixpkgs

```sh
spl bump
```

This moves every spell to the newest `nixpkgs-unstable` commit. Nothing runs
it for you: run it when you want newer packages, then open a pull request. The
tests run on that pull request, on Linux and macOS, so you see whether the
update breaks a spell before you merge it.

`spl bump <commit>` moves to a commit you pick, for example to go back.

After a bump, the first run of each spell downloads its new packages. To get
them all in one go:

```sh
spl warm
```

It builds the environment of every spell, and fills the cache of
`shims/nix-shell` when that is on your `PATH`. A spell made for another system
cannot be built here: `spl warm` names it and says why.

## Writing a spell

```sh
spl new my-spell
```

This makes `my-spell` from a template, with the header above, and opens it in
your editor. `spl edit` opens an existing spell.

A spell starts with one line that says what it does: the first line of its
docstring, or a comment right under the header. `spl list` shows every spell
with that line.

### Versions

A spell with a `--version` option carries its own number. Bump it in the pull
request that changes the spell:

| The change | For example | The number |
|---|---|---|
| A new feature | a new option, one more system it works on | `0.3.2` becomes `0.4.0` |
| A fix | a crash, a wrong answer | `0.3.2` becomes `0.3.3` |
| A break in how you call it | an option renamed or removed | `0.3.2` becomes `1.0.0` |
| Nothing you can see from outside | a tidy-up, a newer nixpkgs | stays as it is |

A new spell starts at `0.1.0`.

## Tests

```sh
tests/run
```

This runs every script in `tests/`. GitHub Actions runs the same command for
every pull request: through `shims/nix-shell` on Linux and macOS, and with
plain `nix-shell` on Linux.

The spell tests are one file per area. Each runs alone, so to test one area,
run its file:

| File | What it tests |
|---|---|
| `tests/spellbook.sh` | `spl`, the shared helpers, and what every xonsh spell must do |
| `tests/spells-small.sh` | the small spells: one tool each, or a few lines of bash |
| `tests/spells-documents.sh` | the spells that read or convert files |
| `tests/spells-git.sh` | the git spells, and `hexdiff` |
| `tests/spells-system.sh` | the spells that read or change the system, against stand-ins |
| `tests/prompts.sh` | the prompts, in a real terminal |

They share their helpers (`expect`, `in_dir` and more) in `tests/lib/checks.sh`.

One of the scripts, `tests/shellcheck.sh`, runs
[shellcheck](https://www.shellcheck.net) on every bash and sh script in the
repo. When it flags a line that is right as it is, say why in a comment and
add `# shellcheck disable=SC...` above the line.
