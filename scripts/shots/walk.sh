#!/usr/bin/env bash
# Runs on the build Mac, in the copied tree (scripts/remote-shots.sh walk).
# Drives the workflow demo by keys and pictures it as it goes. stdin is
# the script, one step a line; $1 is where the pictures go. The whole
# script runs in light only; dark pictures come from snap.
#
#   launch [extra app arguments]   start the demo (fake agents, throwaway data)
#   wait SECONDS
#   size WIDTH HEIGHT              the front window, in points
#   key SPEC                       return, esc, down, cmd+k, shift+r, j, 3, /
#   type TEXT                      the rest of the line
#   click X Y                      points from the front window's top left
#   say NAME                       what the app says to assistive software, to NAME-<appearance>.txt
#   press TEXT                     press the control whose spoken words hold TEXT,
#                                  wherever it is (no position to get wrong)
#   hkey SPEC                      a real key press (reaches a popover or a second window)
#   htype TEXT                     text typed the same way (reaches a panel such as the palette)
#   hclick X Y [right]             a real click (reaches tables and the sidebar)
#   hscroll X Y DX DY [steps]      a trackpad scroll at that point (a swipe when sideways)
#   hdrag X1 Y1 X2 Y2 [ms]         press, move, release; hdragbg does not wait for it
#   hswipe X Y left|right [points] a row swipe on a table (left: trailing actions)
#   screen NAME                    the whole screen (for menus)
#   shot NAME                      the front window, to NAME-<appearance>.png
#   shotall NAME                   every window, to NAME-<n>-<appearance>.png
#   quit
#   # a comment
set -uo pipefail
OUT="$1"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
source scripts/shots/guard.sh
guard
mkdir -p build/shots
if [[ ! -x build/shots/kdrive || scripts/shots/kdrive.swift -nt build/shots/kdrive ]]; then
  swiftc -O scripts/shots/kdrive.swift -o build/shots/kdrive 2>"$OUT/kdrive-build.log" \
    || { echo "walk: kdrive did not build" >&2; exit 4; }
  rm -f "$OUT/kdrive-build.log"
fi
K=build/shots/kdrive
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
STEPS="$(cat)"
# (Read into a variable first: under pipefail, grep -q closing the pipe
# early would make the test fail.)
CONSOLE="$(/usr/sbin/ioreg -n Root -d1)"
if [[ "$CONSOLE" == *'"CGSSessionScreenIsLocked"=Yes'* ]]; then
  echo "walk: the screen is locked: no picture can be taken and the app shows no windows; unlock it and run again" >&2
  exit 6
fi
PID=""
DATA=""

stop() {
  if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$PID" 2>/dev/null || break; sleep 0.5; done
    kill -9 "$PID" 2>/dev/null || true
  fi
  PID=""
  [[ -n "$DATA" ]] && rm -rf "$DATA"
  DATA=""
  # The Debug build shares nothing with the released app, but Launch
  # Services should not offer it either (as scripts/demo.sh).
  [[ -x "$LSREGISTER" ]] && "$LSREGISTER" -u "$ROOT/build/DerivedData/Build/Products/Debug/Kaluta.app" 2>/dev/null || true
}
trap stop EXIT

front() { "$K" windows "$PID" </dev/null | head -1 | cut -d' ' -f1; }

# Where this shell may not picture the screen (no Screen Recording
# permission), the demo pictures its own windows instead.
SELF=""
"$K" canshoot 0 </dev/null || SELF=1
selfshot() {
  rm -f "$OUT/.shots/$1".done "$OUT/.shots/$1"-*.png
  "$K" shot "$PID" "$1" </dev/null
  for _ in $(seq 1 40); do [[ -f "$OUT/.shots/$1.done" ]] && return 0; sleep 0.25; done
  echo "FAILED $1 (the app did not answer)"; return 1
}

for AP in $APPEARANCES; do
  # The app takes its appearance from the system outside snapshot mode
  # (-AppleInterfaceStyle is not honoured), and this script does not
  # change the build Mac's own setting. Dark pictures come from snap.
  if [[ "$AP" == dark ]]; then echo "walk: dark is not available in walk mode; skipped" >&2; continue; fi
  while IFS= read -r line; do
    set -- $line
    step="${1:-}"; shift || true
    case "$step" in
      ''|\#*) ;;
      launch)
        guard
        DATA="$(mktemp -d -t kaluta-walk)"
        style=()
        "$OURS" -KalutaDataDirectory "$DATA" -KalutaDemo YES -KalutaFakeAgents YES \
          -KalutaDemoWorkflows YES -ApplePersistenceIgnoreState YES \
          -KalutaDemoArrivalSeconds 3600 -KalutaWalkShots "$OUT/.shots" ${style[@]+"${style[@]}"} "$@" \
          </dev/null >/dev/null 2>"$OUT/app-$AP.log" &
        PID=$!
        for _ in $(seq 1 60); do [[ -n "$(front)" ]] && break; sleep 0.5; done
        [[ -n "$(front)" ]] || { echo "walk: no window after launch" >&2; exit 5; }
        "$K" activate "$PID" </dev/null
        "$K" size "$PID" "$WIDTH" "$HEIGHT" </dev/null
        sleep 2 ;;
      wait) sleep "$1" ;;
      size) "$K" size "$PID" "$1" "$2" </dev/null; sleep 1 ;;
      key) "$K" key "$PID" "$1" </dev/null || echo "walk: key $1 failed"; sleep 0.6 ;;
      type) "$K" type "$PID" "$*" </dev/null; sleep 0.4 ;;
      click) "$K" click "$PID" "$1" "$2" </dev/null; sleep 0.6 ;;
      htype) "$K" htype "$PID" "$*" </dev/null || echo "walk: htype failed"; sleep 0.4 ;;
      say) "$K" say "$PID" </dev/null > "$OUT/$1-$AP.txt" || echo "walk: say $1 failed" ;;
      press) "$K" press "$PID" "$*" </dev/null || echo "walk: press $* failed"; sleep 0.8 ;;
      hkey) "$K" hkey "$PID" "$1" </dev/null || echo "walk: hkey $1 failed"; sleep 0.6 ;;
      hclick) "$K" hclick "$PID" "$@" </dev/null || echo "walk: hclick $* failed"; sleep 0.6 ;;
      hscroll) "$K" hscroll "$PID" "$@" </dev/null || echo "walk: hscroll $* failed"; sleep 0.8 ;;
      hdrag) "$K" hdrag "$PID" "$@" </dev/null || echo "walk: hdrag $* failed"; sleep 0.6 ;;
      # The drag goes on while the next steps run (a picture mid-resize).
      hdragbg) "$K" hdrag "$PID" "$@" </dev/null & ;;
      hswipe) "$K" hswipe "$PID" "$@" </dev/null || echo "walk: hswipe $* failed"; sleep 1 ;;
      hscrollbg) "$K" hscroll "$PID" "$@" </dev/null & ;;
      # The whole screen: menus are windows no window picture holds.
      screen) screencapture -x "$OUT/$1-$AP.png" </dev/null || echo "FAILED $1-$AP" ;;
      shot)
        kill -0 "$PID" 2>/dev/null || { echo "walk: the app is gone before shot $1" >&2; exit 5; }
        if [[ -n "$SELF" ]]; then
          selfshot "$1" && mv "$OUT/.shots/$1-1.png" "$OUT/$1-$AP.png" 2>/dev/null || echo "FAILED $1-$AP"
        else
          screencapture -x -o -l "$(front)" "$OUT/$1-$AP.png" </dev/null || echo "FAILED $1-$AP"
        fi ;;
      shotall)
        if [[ -n "$SELF" ]]; then
          selfshot "$1" && for f in "$OUT/.shots/$1"-*.png; do
            n="${f##*-}"; mv "$f" "$OUT/$1-${n%.png}-$AP.png"
          done
          continue
        fi
        n=0
        while read -r id _; do
          n=$((n + 1)); screencapture -x -o -l "$id" "$OUT/$1-$n-$AP.png" </dev/null
        done < <("$K" windows "$PID" </dev/null) ;;
      quit) stop ;;
      *) echo "walk: unknown step: $line" >&2 ;;
    esac
  done <<< "$STEPS"
  stop
done
echo "walk: done"
