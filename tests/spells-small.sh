#!/usr/bin/env bash
# Tests for the small spells: one tool each, or a few lines of bash.
# Run it from anywhere: tests/spells-small.sh
#
# tests/lib/checks.sh has the helpers: expect, in_dir, with_stand_ins and more.

# Many checks hand a line of shell to `bash -c` in single quotes, so that it
# runs later, inside the check. shellcheck takes that for a mistake.
# shellcheck disable=SC2016

# shellcheck source=tests/lib/checks.sh
source "$(dirname "$0")/lib/checks.sh"

# --- small bash spells -------------------------------------------------------
expect "< hello there >" cowecho hello there

printf 'one\ntwo\n' >"a b.txt"
printf 'one\n2\n' >b.txt
expect "a b.txt" filediff "a b.txt" b.txt

expect "$(curl --silent --fail --location https://channels.nixos.org/nixos-26.05/git-revision)" get_nix_channel_revision 26.05
expect "Usage:" get_nix_channel_revision

expect "USAGE" yt2mp3 --help
expect "yt2mp3 v" yt2mp3 --version
expect "unknown option: --nope" yt2mp3 --nope

expect "█" qrcode https://example.com
expect "https://example.com" qrcode https://example.com
expect "https://example.com" qrcode https://example.com --large
expect "Usage:" qrcode

# --- forall ------------------------------------------------------------------
# Two folders, one with a space in its name, and a hidden one to skip.
mkdir -p many/one "many/two words" many/.hidden

expect "<a b>" in_dir many forall -- printf "<%s>" "a b"
expect "many/two words" in_dir many forall -- true
expect "HI" in_dir many forall -- 'echo hi | tr a-z A-Z'
in_dir many forall -- touch ran >/dev/null
expect "skipped .hidden" bash -c '[ -e many/.hidden/ran ] && echo "ran in .hidden" || echo "skipped .hidden"'
expect "exit 1" bash -c 'cd many && forall -- false >/dev/null; echo "exit $?"'
# A failure in the first folder must not stop the others.
expect "many/two words" in_dir many forall -- "exit 3"

expect "<a b>" in_dir many forall -p -- printf "<%s>" "a b"
expect "exit 3" bash -c 'cd many && forall -p -- "exit 3" >/dev/null 2>&1; echo "exit $?"'
expect "--jobs needs a number" forall --jobs

# --- showIt ------------------------------------------------------------------
# Five rounds of 0.8 seconds, so this one takes a moment.
expect "< hello >" env TERM=xterm showIt hello

# --- localip -----------------------------------------------------------------
# The address differs per machine. Every IPv4 address has a dot in it.
expect "." localip

# --- most_used_programs ------------------------------------------------------
# It reads ~/.zsh_history and the aliases in ~/.zshrc, so it gets a pretend
# home. nix keeps its download cache, or it would fetch nixpkgs again.
mkdir home
echo "alias gs='git status'" >home/.zshrc
printf ': 1700000000:0;%s\n' gs gs ls >home/.zsh_history
nix_cache=${XDG_CACHE_HOME:-$HOME/.cache}
with_pretend_home() {
  XDG_CACHE_HOME=$nix_cache HOME=$TMP/home "$@"
}

expect "66.67%     2   git" with_pretend_home most_used_programs

# --- small spells that run one tool ------------------------------------------
expect "4" math 2+2
expect "2.50" math "scale=2; 10/4"

expect "Needs 3 parameters" split-video.sh
# Fractional parts, including one shorter than a second.
mkdir video-tools
cat >video-tools/ffmpeg <<'SH'
#!/bin/sh
echo "encode: $*"
exit "${ENCODER_STATUS:-0}"
SH
cat >video-tools/ffprobe <<'SH'
#!/bin/sh
case $2 in
  *-1.mp4) echo "${FIRST_PART:-0.7}" ;;
  *-2.mp4) echo 2.7 ;;
  *) echo 3.4 ;;
esac
SH
chmod +x video-tools/*
split_film() {
  PATH=$TMP/video-tools:$PATH bash "$SPELLS/split-video.sh" "my film.mov" 1000 "-c copy"
  echo "exit $?"
}
expect 'Duration of source video: 3.400000
Part No. 1 starts at 0.000000
encode: -ss 0.000000 -i my film.mov -fs 1000 -c copy my film-1.mp4
Part No. 2 starts at 0.700000
encode: -ss 0.700000 -i my film.mov -fs 1000 -c copy my film-2.mp4
exit 0' split_film
ENCODER_STATUS=1 expect "exit 1" split_film
FIRST_PART=0 expect "Could not read a positive duration" split_film
FIRST_PART=N/A expect "exit 1" split_film

# matrix runs until a key is pressed, so one is piped in.
expect "exit 0" bash -c 'printf x | TERM=xterm matrix >/dev/null 2>&1; echo "exit $?"'
# matrix reads the key with cat. A pretend cat presses one on its 60th call. By
# then, on a pretend screen of 10 by 10, a column has reached the bottom and is
# being wiped from the top: a space is printed at a row and a column. bash runs
# the spell, or nix would put the real tools first.
mkdir matrix-tools
printf '#!/bin/sh\necho >>calls.txt\n[ "$(wc -l <calls.txt)" -lt 60 ] || echo x\n' >matrix-tools/cat
printf '#!/bin/sh\necho 10\n' >matrix-tools/tput
chmod +x matrix-tools/*
TERM=xterm PATH=$TMP/matrix-tools:$PATH bash "$SPELLS/matrix" </dev/null >rain.txt 2>/dev/null
expect "letters fall" bash -c 'grep -Eq "\[[12];32m[01]" rain.txt && echo "letters fall"'
expect "columns are wiped" bash -c 'grep -Eq "\[[0-9]+;[0-9]+H " rain.txt && echo "columns are wiped"'

# clean_downloads_folder sorts ~/Downloads, so it works on the pretend home.
mkdir home/Downloads
touch home/Downloads/photo.png home/Downloads/scan.bmp home/Downloads/notes.pdf home/Downloads/unknown.xyz
with_pretend_home clean_downloads_folder
expect "photo.png" ls home/Downloads/Images
expect "scan.bmp" ls home/Downloads/Images
expect "notes.pdf" ls home/Downloads/Documents
expect "unknown.xyz" ls home/Downloads/Misc
echo first >home/Downloads/Documents/notes.pdf
echo second >home/Downloads/notes.pdf
with_pretend_home clean_downloads_folder
expect first cat home/Downloads/Documents/notes.pdf
expect second cat "home/Downloads/Documents/notes (1).pdf"

# --- gensecret ---------------------------------------------------------------
expect "64 characters" bash -c 'echo "$(gensecret | tr -d "\n" | wc -c | tr -d " ") characters"'
expect "16 characters" bash -c 'echo "$(gensecret 8 | tr -d "\n" | wc -c | tr -d " ") characters"'
expect "gensecret v" gensecret --version
expect "USAGE" gensecret nope

# --- bash_color and keygen ---------------------------------------------------
expect "USAGE" bash_color --help
expect "bash_color v" bash_color --version
expect " TEST " bash_color 255 0 0
expect "USAGE" keygen --help
expect "keygen v" keygen --version
expect "USAGE" keygen nope

# --- review ------------------------------------------------------------------
# difit comes from npm, so this needs the network. A real review opens a
# browser, so only the help is checked here.
expect "Usage: difit" review --help

# --- serve -------------------------------------------------------------------
mkdir -p site/pictures "site/pictures/a folder"
echo "hello from serve" >site/index.html
echo "plain words" >site/notes.txt
touch -t 202001010000 site/pictures/old.png
touch -t 202101010000 "site/pictures/new & #1.png"
# A link to itself, a link to the folder above it, and a linked folder.
mkdir -p site/links linked
ln -s itself site/links/itself
ln -s .. site/links/above
ln -s ../../linked site/links/linked
echo "one" >linked/inside.txt
echo "<p>é" >site/accents.html
echo '<meta charset="latin1">' >site/own-charset.html
echo "é" >site/accents.md

# wait_for <link>: wait until a server answers.
wait_for() {
  local _
  for _ in $(seq 120); do
    curl --silent --globoff --max-time 2 --output /dev/null "$1" && return
    sleep 0.5
  done
}

# cmp_text <text> <command...>: say "same" when the command prints that line and nothing else.
cmp_text() {
  local wanted=$1
  shift
  [[ $("$@") == "$wanted" ]] && echo same
}

# The first run may have to build the environment, so the others wait for it.
serve 8765 --bind 127.0.0.1 --directory site >serve.log 2>&1 &
servers=$!
wait_for http://127.0.0.1:8765/

serve site 8765 --bind 127.0.0.1 --no-reload --qr >next.log 2>&1 &
servers="$servers $!"
# Not with with_stand_ins: $! would be the shell around it, not the server.
PATH=$SPELLS/tests/stand-ins:$PATH serve --qr --tailnet site 8776 >tailnet.log 2>&1 &
servers="$servers $!"
wait_for http://127.0.0.1:8766/
wait_for "http://[::1]:8776/"
serve site 8786 --qr >qr.log 2>&1 &
servers="$servers $!"
wait_for http://127.0.0.1:8786/

expect "hello from serve" curl --silent http://127.0.0.1:8765/
expect "/.serve/reload.js" curl --silent http://127.0.0.1:8765/index.html
expect "location.reload" curl --silent http://127.0.0.1:8765/.serve/reload.js
expect "same" cmp_text "plain words" curl --silent http://127.0.0.1:8765/notes.txt
expect "text/plain; charset=utf-8" curl --silent --head http://127.0.0.1:8765/notes.txt
expect "text/html; charset=utf-8" curl --silent --head http://127.0.0.1:8765/accents.html
expect "text/html; charset=utf-8" curl --silent --head http://127.0.0.1:8766/accents.html
expect "same" cmp_text "Content-Type: text/html" \
  bash -c 'curl --silent --head "$1" | tr -d "\r" | grep Content-Type' _ http://127.0.0.1:8765/own-charset.html
expect "text/markdown; charset=utf-8" curl --silent --head http://127.0.0.1:8765/accents.md
expect "Location: /pictures/" curl --silent --head http://127.0.0.1:8765/pictures
expect "404" curl --silent --head http://127.0.0.1:8765/nope.html
expect "404" curl --silent --head --path-as-is http://127.0.0.1:8765/../serve.log

# headers <curl arguments...>: only the headers of an answer to a real GET.
headers() {
  curl --silent --output /dev/null --dump-header - "$@" | tr -d '\r'
}

# etag <link> <curl arguments...>: the version of a file, as the server names it.
etag() {
  headers "$@" | sed -n 's/^ETag: //p'
}

# A part of a file, for videos and for downloads that go on where they stopped.
printf '0123456789' >site/ten.bin
ten=http://127.0.0.1:8765/ten.bin
expect "same" cmp_text "234" curl --silent --range 2-4 "$ten"
expect "same" cmp_text "789" curl --silent --range 7-99 "$ten"
expect "same" cmp_text "89" curl --silent --range -2 "$ten"
expect "same" cmp_text "0123456789" curl --silent "$ten"
expect "Content-Range: bytes 2-4/10" headers --range 2-4 "$ten"
expect "416" headers --range 10- "$ten"
expect "200 OK" headers --range 0-1,4-5 "$ten"
expect "206" headers --range 2-4 --header "If-Range: $(etag "$ten")" "$ten"
expect "200 OK" headers --range 2-4 --header 'If-Range: "older"' "$ten"

# One connection for many files, also after an answer without content.
expect "same" cmp_text "100" curl --silent --output one --output two --output three \
  --write-out '%{num_connects}' "$ten" http://127.0.0.1:8765/ "$ten"

# What the browser has already is not sent again.
expect "304" headers --header "If-None-Match: $(etag "$ten")" "$ten"
expect "304" headers --header "If-None-Match: $(etag http://127.0.0.1:8765/)" http://127.0.0.1:8765/
expect "200 OK" headers --header 'If-None-Match: "older"' "$ten"

# Text is packed for a browser that can unpack it, and is the same text after.
seq 5000 >site/long.txt
long=http://127.0.0.1:8765/long.txt
expect "Content-Encoding: gzip" headers --compressed "$long"
expect "same" cmp_text "$(seq 5000)" curl --silent --compressed "$long"
expect "same" cmp_text "$(seq 5000)" curl --silent "$long"
expect "no gzip" bash -c 'curl --silent --head "$1" | grep -i content-encoding || echo no gzip' _ "$long"

# The gallery: newest first, with safe names.
gallery=http://127.0.0.1:8765/pictures/
expect 'src="./new%20%26%20%231.png"' curl --silent "$gallery"
expect "new &amp; #1.png" curl --silent "$gallery"
expect 'href="./a%20folder/"' curl --silent "$gallery"
expect "new old" bash -c 'curl --silent "$1" | grep -o "src=\"./[a-z]*" | cut -d/ -f2 | xargs' _ "$gallery"

# A change in the folder gives another answer. No change gives the same one.
changes=http://127.0.0.1:8765/.serve/changes
before=$(curl --silent "$changes")
sleep 0.6
expect "$before" curl --silent "$changes"
echo "more words" >>site/notes.txt
sleep 0.6
expect "changed" bash -c '[[ $(curl --silent "$1") != "$2" ]] && echo changed' _ "$changes" "$before"

# Also in a linked folder. A link to a folder above does not go round forever.
before=$(curl --silent "$changes")
echo "two" >>linked/inside.txt
sleep 0.6
expect "changed" bash -c '[[ $(curl --silent --max-time 5 "$1") != "$2" ]] && echo changed' _ "$changes" "$before"

# A link to itself does not break the page of its folder.
expect 'href="./linked/"' curl --silent http://127.0.0.1:8765/links/

# A taken port: the next one. And --no-reload leaves pages as they are.
expect "Port 8765 is taken, so this is port 8766" cat next.log
expect "same" cmp_text "hello from serve" curl --silent http://127.0.0.1:8766/

# --tailnet listens on the address that tailscale gives, and only there.
expect "http://stand-in:8776/  (or http://[::1]:8776/)" cat tailnet.log
expect "█" cat tailnet.log
expect "hello from serve" curl --silent --globoff "http://[::1]:8776/"
expect "Could not connect" curl --silent --show-error http://127.0.0.1:8776/

# A phone cannot open localhost, so the QR code has the address on the network.
expect "For your phone: http://$(localip):8786/" cat qr.log
expect "█" cat qr.log
expect "No QR code: only this computer can open 127.0.0.1" cat next.log

# shellcheck disable=SC2086
kill $servers 2>/dev/null
# shellcheck disable=SC2086
wait $servers 2>/dev/null
expect "Could not connect" curl --silent --show-error http://127.0.0.1:8765/

expect "Usage:" serve --help
expect "serve v" serve --version
expect "There is no folder" serve ./nope
expect "is not a port" serve 70000
# Only digits is a port, but not with "./" before it.
expect "There is no folder" serve ./70000
expect "{program} ./2024" sed -n '/^Examples:/,/^Needs/p' "$SPELLS/serve"
expect "Give one port, not 2" serve 8000 9000
expect "not both" serve --tailnet --bind 127.0.0.1

finish
