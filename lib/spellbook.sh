# shellcheck shell=bash
# The helpers that the bash spells share. A spell loads them with:
#
#   source "$(dirname "${BASH_SOURCE[0]}")/lib/spellbook.sh"
#
# A Git spell in lib/git/ sources ../spellbook.sh relative to its resolved path.
#
# A helper goes in here once two spells need it. The xonsh spells have a file
# of their own, lib/spellbook.xsh.
#
# Written for bash 3.2, the one macOS ships.

# help_section <title>: print the title of a help section in bold capitals.
# (tr, not ${*^^}: bash 3.2 has no ^^.)
help_section() {
  printf '\033[1m%s\033[0m' "$(echo "$*" | tr '[:lower:]' '[:upper:]')"
}

# to_clipboard: copy what comes in to the clipboard, with the tool this
# system has. With no such tool it fails without a word, so the spell can say
# what it does instead.
to_clipboard() {
  if [[ -n ${WAYLAND_DISPLAY-} ]] && command -v wl-copy >/dev/null; then
    wl-copy
  elif command -v pbcopy >/dev/null; then
    pbcopy
  elif command -v xsel >/dev/null; then
    xsel --input --clipboard
  else
    return 1
  fi
}

# default_branch [<remote>]: the default branch of the remote (origin unless
# you name one): what its HEAD points at, or main, or master. The same rule as
# default_branch in lib/spellbook.xsh.
default_branch() {
  local remote=${1:-origin} head name
  if head=$(git symbolic-ref --short "refs/remotes/$remote/HEAD" 2>/dev/null); then
    echo "${head#"$remote"/}"
    return
  fi

  # A repo that was not cloned has no <remote>/HEAD. Look for the branch itself.
  for name in main master; do
    if git show-ref --verify --quiet "refs/remotes/$remote/$name" ||
      git show-ref --verify --quiet "refs/heads/$name"; then
      echo "$name"
      return
    fi
  done
  echo main
}
