#!/usr/bin/env bash
# Take pictures of the Debug app on the build Mac: the demo mailbox with
# fake agents in a throwaway data directory, never an account. The window
# server's picture of the window is used, so glass and SwiftUI content
# that the app's own drawing leaves blank are in it.
#
# Usage:
#   scripts/remote-shots.sh sync                 copy the working tree there
#   scripts/remote-shots.sh build                sync, then build the app
#   scripts/remote-shots.sh snap LIST OUTDIR     one picture per line of LIST
#   scripts/remote-shots.sh walk SCRIPT OUTDIR   drive the demo by keys
#
# LIST: lines of `name | extra -KalutaSnapshot… arguments` (# for comments).
# Each is taken light and dark at 1200 points wide; set APPEARANCES and
# WIDTH to change that. SCRIPT: see scripts/shots/walk.sh.
#
# The build Mac is the ssh host of scripts/remote-gate.sh, whose lock this
# shares, so a gate run and a picture run never overlap. It needs a user
# logged in at its desktop. The released app there is never opened, and a
# run stops if any Kaluta other than its own is running.
set -uo pipefail

MODE="${1:-}"
HOST="${KALUTA_BUILD_HOST:-kaluta-build}"
DIR="${KALUTA_BUILD_DIR:-Builds/kaluta}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$DIR.lock"

usage() { sed -n '7,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,3\}//' >&2; exit 2; }
remote() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$HOST" "$@"; }

remote true 2>/dev/null || { echo "remote-shots: cannot reach the build Mac ($HOST)" >&2; exit 3; }

ME="$(scutil --get LocalHostName 2>/dev/null || hostname):$$"
waited=0
until remote "mkdir -p '$(dirname "$DIR")' && mkdir '$LOCK' 2>/dev/null && echo '$ME' > '$LOCK/holder'"; do
  if remote "find '$LOCK' -maxdepth 0 -mmin +180 | grep -q ."; then remote "rm -rf '$LOCK'"; continue; fi
  (( waited >= 5400 )) && { echo "remote-shots: gave up waiting for $(remote "cat '$LOCK/holder'" 2>/dev/null)" >&2; exit 3; }
  (( waited == 0 )) && echo "remote-shots: waiting for $(remote "cat '$LOCK/holder'" 2>/dev/null)"
  sleep 15; waited=$((waited + 15))
done
trap 'remote "rm -rf \"$LOCK\"" 2>/dev/null' EXIT
trap 'exit 130' INT TERM

sync_tree() {
  rsync -a --delete \
    --exclude '/target/' --exclude '/build/' --exclude '/macos/Local.xcconfig' \
    --exclude 'DerivedData/' --exclude 'xcuserdata/' --exclude '*.xcframework' \
    --exclude '.DS_Store' --exclude '.dolt/' --exclude '*.db' --exclude '*.db-*' \
    --exclude '.beads/proxieddb/' --exclude '*.gate.lock*' \
    "$ROOT/" "$HOST:$DIR/" || { echo "remote-shots: copying the tree failed" >&2; exit 3; }
}

# Runs a script of the copied tree there, with stdin, and brings back
# what it wrote under its output directory.
run_there() { # script, input file, local outdir
  local script="$1" input="$2" out="$3" there status
  there="$(remote 'mktemp -d -t kaluta-shots')" || exit 3
  remote "
    export PATH=/opt/homebrew/bin:/opt/homebrew/opt/rustup/bin:\$HOME/.cargo/bin:\$PATH
    cd '$DIR' && APPEARANCES='${APPEARANCES:-light dark}' WIDTH='${WIDTH:-1200}' HEIGHT='${HEIGHT:-760}' \
      caffeinate -dis bash '$script' '$there'" < "$input"
  status=$?
  mkdir -p "$out"
  remote "cd '$there' && tar cf - ." | tar xf - -C "$out"
  remote "rm -rf '$there'"
  return $status
}

case "$MODE" in
  sync) sync_tree ;;
  build)
    sync_tree
    remote "
      export PATH=/opt/homebrew/bin:/opt/homebrew/opt/rustup/bin:\$HOME/.cargo/bin:\$PATH
      ulimit -n 10240
      cd '$DIR' && caffeinate -is scripts/test-macos.sh build" ;;
  snap) [[ $# -eq 3 ]] || usage; sync_tree; run_there scripts/shots/snap.sh "$2" "$3" ;;
  walk) [[ $# -eq 3 ]] || usage; sync_tree; run_there scripts/shots/walk.sh "$2" "$3" ;;
  *) usage ;;
esac
