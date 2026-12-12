#!/usr/bin/env bash
# Run the checks on another Mac, so this one stays free while they run.
# Copies the working tree (uncommitted changes included) to the build Mac,
# runs the same scripts there, and exits with THEIR status, so it gates a
# commit like scripts/gate.sh does: scripts/remote-gate.sh && git commit ...
#
# Usage: scripts/remote-gate.sh [gate|macos|all]
#   gate   scripts/gate.sh (the Rust checks; the default)
#   macos  scripts/test-macos.sh test (the app's tests)
#   all    both, stopping at the first failure
#
# The build Mac is the ssh host `kaluta-build` (an entry in ~/.ssh/config
# with key login), or $KALUTA_BUILD_HOST. It needs Xcode, rustup, xcodegen
# and cargo-deny, and a user logged in at its desktop for the app's tests.
# The copy lives in ~/$KALUTA_BUILD_DIR (default Builds/kaluta) there, with
# its own target/ and build/. Its Debug builds are ad-hoc signed unless
# that copy has its own macos/Local.xcconfig, which is left alone.
#
# One run at a time: a second caller waits for the first. On failure the
# full logs are copied back to build/remote/.
set -uo pipefail

MODE="${1:-gate}"
HOST="${KALUTA_BUILD_HOST:-kaluta-build}"
DIR="${KALUTA_BUILD_DIR:-Builds/kaluta}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$DIR.lock"
WAIT_MINUTES=90   # how long to wait for another run
STALE_MINUTES=180 # a lock older than this was left by a run that died

case "$MODE" in
  gate)  RUN='scripts/gate.sh' ;;
  macos) RUN='scripts/test-macos.sh test' ;;
  all)   RUN='scripts/gate.sh && scripts/test-macos.sh test' ;;
  *) echo "usage: scripts/remote-gate.sh [gate|macos|all]" >&2; exit 2 ;;
esac

remote() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$HOST" "$@"; }

if ! remote true 2>/dev/null; then
  echo "remote-gate: cannot reach the build Mac ($HOST); run scripts/gate.sh here instead" >&2
  exit 3
fi

# Take the lock (mkdir is atomic). The directory's age tells a dead run's
# lock from a live one's.
ME="$(scutil --get LocalHostName 2>/dev/null || hostname):$$"
waited=0
until remote "mkdir -p '$(dirname "$DIR")' && mkdir '$LOCK' 2>/dev/null && echo '$ME' > '$LOCK/holder'"; do
  if remote "find '$LOCK' -maxdepth 0 -mmin +$STALE_MINUTES | grep -q ."; then
    echo "remote-gate: removing a lock older than $STALE_MINUTES minutes"
    remote "rm -rf '$LOCK'"
    continue
  fi
  if (( waited >= WAIT_MINUTES * 60 )); then
    echo "remote-gate: gave up after $WAIT_MINUTES minutes waiting for $(remote "cat '$LOCK/holder'" 2>/dev/null)" >&2
    exit 3
  fi
  (( waited == 0 )) && echo "remote-gate: waiting for $(remote "cat '$LOCK/holder'" 2>/dev/null)"
  sleep 15; waited=$((waited + 15))
done
trap 'remote "rm -rf \"$LOCK\"" 2>/dev/null' EXIT
trap 'exit 130' INT TERM

# The tree as it stands, without what a build makes. .git goes too:
# `cargo xtask check-brand` lists files with git.
if ! rsync -a --delete \
  --exclude '/target/' --exclude '/build/' --exclude '/macos/Local.xcconfig' \
  --exclude 'DerivedData/' --exclude 'xcuserdata/' --exclude '*.xcframework' \
  --exclude '.DS_Store' --exclude '.dolt/' --exclude '*.db' --exclude '*.db-*' \
  --exclude '.beads/proxieddb/' --exclude '*.gate.lock*' \
  "$ROOT/" "$HOST:$DIR/"; then
  echo "remote-gate: copying the tree to $HOST failed" >&2
  exit 3
fi

# -tt: if this script is stopped, the remote run is stopped with it rather
# than left building. caffeinate keeps the build Mac awake for the run.
ssh -tt -o BatchMode=yes "$HOST" "
  export PATH=/opt/homebrew/bin:/opt/homebrew/opt/rustup/bin:\$HOME/.cargo/bin:\$PATH
  # An ssh session gets 256 open files; the tests open more databases
  # than that at once.
  ulimit -n 10240
  cd '$DIR' && caffeinate -is bash -c '$RUN'
" 2>/dev/null | tr -d '\r'
status=${PIPESTATUS[0]}

if [[ $status -ne 0 ]]; then
  mkdir -p "$ROOT/build/remote"
  # Whichever of the two logs the run made.
  remote "cd '$DIR/build' && tar cf - check.log xcodebuild.log 2>/dev/null" \
    | tar xf - -C "$ROOT/build/remote" 2>/dev/null
  echo "remote-gate: failed ($status) on $HOST; full logs: build/remote/"
fi
exit $status
