#!/usr/bin/env bash
# Runs on the build Mac, in the copied tree (scripts/remote-shots.sh snap).
# stdin: lines of `name | extra arguments`; $1: where the pictures go.
set -uo pipefail
OUT="$1"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
source scripts/shots/guard.sh
failed=0
while IFS='|' read -r name args; do
  name="$(echo "$name" | xargs)"
  [[ -z "$name" || "$name" == \#* ]] && continue
  for ap in $APPEARANCES; do
    guard
    # shellcheck disable=SC2086
    if ! SNAPSHOT_LOG="$OUT/$name-$ap.log" scripts/snapshot.sh "$OUT/$name-$ap.png" \
        -KalutaSnapshotMode report -KalutaSnapshotAppearance "$ap" \
        -KalutaSnapshotWidth "$WIDTH" $args </dev/null >/dev/null 2>&1 \
        || [[ ! -s "$OUT/$name-$ap.png" ]]; then
      echo "FAILED $name-$ap"; failed=$((failed + 1))
    else
      rm -f "$OUT/$name-$ap.log"
    fi
  done
done
echo "snap: done, $failed failed"
[[ $failed -eq 0 ]]
