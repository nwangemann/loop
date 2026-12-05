#!/bin/sh
# Write the play mode's sounds as WAV files, to listen to on the Mac without the app:
# each drum pad, the kit, each synth patch and a short demo loop.
#
# usage: scripts/audition.sh [folder]     (default build/audition)
set -eu
cd "$(dirname "$0")/.."
out="${1:-build/audition}"
swift run --package-path LoopCore -c release --quiet Audition "$out"
echo "==> open \"$out\""
