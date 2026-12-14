#!/bin/zsh
# Launches the debug build in a review scene, captures it, and copies the PNG to Review/.
# Usage: scripts/capture.sh <scene> <light|dark> [name|none] [extra launch arguments…]
set -euo pipefail
cd "$(dirname "$0")/.."
scene=$1 appearance=$2 name=${3:-$1-$2}
shift $(( $# < 3 ? $# : 3 ))
extra=("$@")
app="build/DerivedData/Build/Products/Debug/Pli.app"
captures=~/Downloads/PliCaptures
rm -f "$captures/$name.png"
# Prepared in the background; when the harness prints "Ready", one reopen brings Pli to the front
# for the instant of the capture, after which it quits. It never stays in front.
run() {
  capture=(-PliCapture "$name"); [[ $name == none ]] && capture=()
  # Watchdog: a scene that hangs is killed rather than left running (and possibly in front).
  ( sleep 120; pkill -f "$app/Contents/MacOS/Pli -PliScene $scene " && print "Check failed: $scene timed out" ) &
  watchdog=$!
  "$app/Contents/MacOS/Pli" -PliScene "$scene" -PliAppearance "$appearance" "${capture[@]}" \
    -ApplePersistenceIgnoreState YES "${extra[@]}" 2>&1 | while IFS= read -r line; do
    case $line in
      Ready*) open "$app" 2>/dev/null || true ;;
      Captur*|Verified*|Check*|Not\ run*|Menu\ bar*|Status*) print -r -- "$line" ;;
    esac
  done
  kill $watchdog 2>/dev/null || true
}
# Retry a capture caught mid-animation (scaled) or while another app kept the front.
for attempt in 1 2 3; do
  rm -f "$captures/$name.png"
  out=$(run 2>&1); print -r -- "$out"
  [[ $out == *"scaled"* || $out == *"not frontmost"* || $out == *"noWindow"* ]] || break
  sleep 1
done
[[ $name == none ]] && exit 0
if [[ -f "$captures/$name.png" ]]; then
  cp "$captures/$name.png" "Review/$name.png" && echo "Review/$name.png"
else
  echo "no capture for $name" >&2
  exit 1
fi
