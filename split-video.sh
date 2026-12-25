#!/usr/bin/env nix-shell
#! nix-shell -I nixpkgs=https://github.com/NixOS/nixpkgs/archive/c6886d43ba48ee635b6fdd0959ce725b4d72efd2.tar.gz
#! nix-shell -p ffmpeg
#! nix-shell -i bash

# Split a video into parts no bigger than a given size, with ffmpeg.
#
# SOURCE: https://stackoverflow.com/a/52158160/8222710
# SOLUTION: ffmpeg -i 2021-12-21\ 12-10-23.mp4 -c copy -map 0 -segment_time 180 -f segment pr26_%03d.mp4

# Short script to split videos by filesize using ffmpeg by LukeLR

if [ $# -ne 3 ]; then
  echo 'Illegal number of parameters. Needs 3 parameters:'
  echo 'Usage:'
  echo './split-video.sh FILE SIZELIMIT "FFMPEG_ARGS"'
  echo
  echo 'Parameters:'
  echo '    - FILE:        Name of the video file to split'
  echo '    - SIZELIMIT:   Maximum file size of each part (in bytes)'
  echo '    - FFMPEG_ARGS: Additional arguments to pass to each ffmpeg-call'
  echo '                   (video format and quality options etc.)'
  echo

  exit 1
fi

FILE="$1"
SIZELIMIT="$2"
FFMPEG_ARGS="$3"

# Keep ffprobe's fractions of a second. Rounding each part down can leave
# the next part starting at exactly the same place.
duration_of() {
  local duration fraction
  duration=$(ffprobe -i "$1" -show_entries format=duration -v quiet -of default=noprint_wrappers=1:nokey=1) || return 1
  [[ $duration =~ ^([0-9]+)([.]([0-9]+))?$ ]] || return 1
  fraction=${BASH_REMATCH[3]}000000
  echo "$((10#${BASH_REMATCH[1]} * 1000000 + 10#${fraction:0:6}))"
}

# ffmpeg expects seconds. Internally all times are in microseconds.
seconds() {
  printf '%d.%06d' "$(($1 / 1000000))" "$(($1 % 1000000))"
}

if ! duration=$(duration_of "$FILE") || ((duration == 0)); then
  echo "Could not read the duration of $FILE" >&2
  exit 1
fi

echo "Duration of source video: $(seconds "$duration")"
read -r -a options <<<"$FFMPEG_ARGS"
start=0
i=1
while ((start < duration)); do
  part="${FILE%.*}-$i.mp4"
  echo "Part No. $i starts at $(seconds "$start")"
  ffmpeg -ss "$(seconds "$start")" -i "$FILE" -fs "$SIZELIMIT" "${options[@]}" "$part" || exit 1
  if ! length=$(duration_of "$part") || ((length == 0)); then
    echo "Could not read a positive duration for $part" >&2
    exit 1
  fi
  start=$((start + length))
  i=$((i + 1))
done
