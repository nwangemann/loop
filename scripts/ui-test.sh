#!/bin/sh
# Run the UI tests in an iOS Simulator. They use the demo input, so no microphone is needed.
#
# usage: scripts/ui-test.sh [simulator id]   (default: the project's iPhone 17)
set -eu
cd "$(dirname "$0")/.."

device="${1:-40729A3C-1835-4AAA-B6B1-38FC24F1FEF0}"

echo "==> UI tests ($device)"
mkdir -p build
if ! xcodebuild \
  -project Loop.xcodeproj \
  -scheme Loop \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build \
  -parallel-testing-enabled NO \
  test >build/ui-test.log 2>&1; then
  grep -E "(error:|failed|Test Case .* failed)" build/ui-test.log | sort -u | head -40
  echo "==> UI TESTS FAILED (full log: build/ui-test.log)"
  exit 1
fi
grep -E "Test Case .* passed|Executed [0-9]+ tests" build/ui-test.log | sort -u
echo "==> OK"
