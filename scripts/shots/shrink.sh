#!/usr/bin/env bash
# Makes a review's pictures small enough to commit: halves Retina
# captures to one pixel a point and reduces them to a palette
# (pngquant, from Homebrew). Each picture is done once; the names done
# are kept in .shrunk beside them.
#   scripts/shots/shrink.sh docs/design-review/2026-12/img
set -euo pipefail
command -v pngquant >/dev/null || { echo "shrink: brew install pngquant" >&2; exit 2; }
done_list="$1/.shrunk"
touch "$done_list"
find "$1" -name '*.png' -print0 | while IFS= read -r -d '' f; do
  grep -qxF "$f" "$done_list" && continue
  w=$(sips -g pixelWidth "$f" | awk '/pixelWidth/{print $2}')
  h=$(sips -g pixelHeight "$f" | awk '/pixelHeight/{print $2}')
  if [ "$w" -ge 1600 ] && [ $((w % 2)) -eq 0 ] && [ $((h % 2)) -eq 0 ]; then
    sips -z $((h / 2)) $((w / 2)) "$f" >/dev/null
  fi
  pngquant --quality 70-95 --skip-if-larger --force --ext .png "$f" || true
  echo "$f" >> "$done_list"
done
