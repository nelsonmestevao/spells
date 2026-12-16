#!/usr/bin/env nix-shell
#! nix-shell -I nixpkgs=https://github.com/NixOS/nixpkgs/archive/898d20eb25585b8c1943adfe41b3da52a14f4575.tar.gz
#! nix-shell -p shellcheck
#! nix-shell -i bash
# Run shellcheck on every bash and sh script in the repo: spells, tests,
# stand-ins and the nix-shell wrapper.
#
# Needs from your system: git, to list the files.

cd "$(dirname "$0")/.." || exit 1

# shell_of <file>: bash or sh, the shell the file is written for. Fails for
# any other file. A spell with a nix-shell header names its shell on the
# `-i` line, where shellcheck does not look. A file that is only ever sourced
# (lib/spellbook.sh, tests/lib/checks.sh) has no `#!` line, and names its
# shell in a shellcheck comment.
shell_of() {
  local first shell
  first=$(head -c 200 "$1" 2>/dev/null | tr -d '\0' | head -n 1)
  case $first in
    '#!/usr/bin/env nix-shell') shell=$(sed -n 's/^#! nix-shell -i \([a-z0-9]*\).*/\1/p' "$1" | head -n 1) ;;
    '#!'*) shell=${first##*[/ ]} ;;
    '# shellcheck shell='*) shell=${first#*=} ;;
    *) return 1 ;;
  esac
  [[ $shell == bash || $shell == sh ]] && echo "$shell"
}

checks=0
failed=0

# Tracked files, and new ones that are not ignored.
while IFS= read -r file; do
  # The Git entry points are links to the sources under lib/git.
  [[ -L $file ]] && continue
  shell=$(shell_of "$file") || continue
  checks=$((checks + 1))
  # --external-sources: also read the file that a spell or a test sources.
  if shellcheck --external-sources --shell="$shell" "$file"; then
    echo "ok    $file"
  else
    echo "FAIL  $file"
    failed=$((failed + 1))
  fi
done < <(git ls-files --cached --others --exclude-standard)

echo
echo "$checks checks, $failed failed"
[[ $failed -eq 0 ]]
