#!/bin/sh
# Run the UI tests in an iOS Simulator. They use the demo input, so no microphone is needed.
#
# usage: scripts/ui-test.sh [simulator id]
#   With no id, runs on the simulator named $LOOP_SIMULATOR_NAME (default "iPhone 17").
set -eu
cd "$(dirname "$0")/.."

if [ $# -ge 1 ]; then
  destination="platform=iOS Simulator,id=$1"
else
  destination="platform=iOS Simulator,name=${LOOP_SIMULATOR_NAME:-iPhone 17}"
fi

echo "==> UI tests ($destination)"
mkdir -p build
if ! xcodebuild \
  -project Loop.xcodeproj \
  -scheme Loop \
  -configuration Debug \
  -destination "$destination" \
  -derivedDataPath build \
  -parallel-testing-enabled NO \
  test >build/ui-test.log 2>&1; then
  grep -E "(error:|failed|Test Case .* failed)" build/ui-test.log | sort -u | head -40
  echo "==> UI TESTS FAILED (full log: build/ui-test.log)"
  exit 1
fi
grep -E "Test Case .* passed|Executed [0-9]+ tests" build/ui-test.log | sort -u
echo "==> OK"
