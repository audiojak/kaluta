# Sourced by the picture scripts on the build Mac. Stops the run if any
# Kaluta (or OpenAGC) other than this tree's Debug build is running: the
# released app must never be driven or pictured.
OURS="$(pwd)/build/DerivedData/Build/Products/Debug/Kaluta.app/Contents/MacOS/Kaluta"
guard() {
  local other
  other="$(pgrep -fl '(Kaluta|OpenAGC)\.app/Contents/MacOS/' | grep -v -F "$OURS" || true)"
  if [[ -n "$other" ]]; then
    echo "shots: another Kaluta is running here; stopping: $other" >&2
    exit 4
  fi
  [[ -x "$OURS" ]] || { echo "shots: build the app first (scripts/remote-shots.sh build)" >&2; exit 4; }
}
