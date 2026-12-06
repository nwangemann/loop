#!/bin/sh
# Run the UI tests in an iOS Simulator. They use the demo input, so no microphone is needed.
#
# usage: scripts/ui-test.sh [simulator id] [what ...]
#   With no id, runs on the simulator named $LOOP_SIMULATOR_NAME (default "iPhone 17").
#   With nothing after the id, runs every UI test (about 14 minutes). Otherwise only what is
#   named, each one of:
#     create | analyze       the tests of one mode (CreateModeUITests, AnalyzeModeUITests)
#     testSomething          one test, found by name in LoopUITests/
#     SomeClass/testSomething
set -eu
cd "$(dirname "$0")/.."

if [ $# -ge 1 ]; then
  destination="platform=iOS Simulator,id=$1"
  shift
else
  destination="platform=iOS Simulator,name=${LOOP_SIMULATOR_NAME:-iPhone 17}"
fi

only=""
for what in "$@"; do
  case "$what" in
    create) only="$only -only-testing:LoopUITests/CreateModeUITests" ;;
    analyze) only="$only -only-testing:LoopUITests/AnalyzeModeUITests" ;;
    */*) only="$only -only-testing:LoopUITests/$what" ;;
    *)
      file=$(grep -l "func $what()" LoopUITests/*.swift | head -1)
      if [ -z "$file" ]; then
        echo "no UI test named $what"
        exit 2
      fi
      only="$only -only-testing:LoopUITests/$(basename "$file" .swift)/$what"
      ;;
  esac
done

echo "==> UI tests ($destination)${only:+:$only}"
mkdir -p build
# $only is a list of separate arguments, so it is left unquoted on purpose.
# shellcheck disable=SC2086
if ! xcodebuild \
  -project Loop.xcodeproj \
  -scheme Loop \
  -configuration Debug \
  -destination "$destination" \
  -derivedDataPath build \
  -parallel-testing-enabled NO \
  $only \
  test >build/ui-test.log 2>&1; then
  grep -E "(error:|failed|Test Case .* failed)" build/ui-test.log | sort -u | head -40
  echo "==> UI TESTS FAILED (full log: build/ui-test.log)"
  exit 1
fi
grep -E "Test Case .* passed|Executed [0-9]+ tests" build/ui-test.log | sort -u
echo "==> OK"
