#!/bin/sh
# Full local check: core unit tests, then a build of the app for the simulator.
set -eu
cd "$(dirname "$0")/.."

echo "==> LoopCore tests"
swift test --package-path LoopCore --quiet

echo "==> App build (iOS Simulator)"
mkdir -p build
if ! xcodebuild \
  -project Loop.xcodeproj \
  -scheme Loop \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build \
  -quiet \
  build >build/check.log 2>&1; then
  # The raw log repeats each compiler command; show only the diagnostics.
  grep -E '(error|warning):' build/check.log | sort -u
  echo "==> BUILD FAILED (full log: build/check.log)"
  exit 1
fi
grep -E 'warning:' build/check.log | sort -u || true

echo "==> OK"
