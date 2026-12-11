# Development

How to check and test Loop. To build and run it, see the [README](../README.md#build-and-run).

## Check and test

```sh
./scripts/check.sh     # core tests on the Mac, then a simulator build of the app and UI tests
./scripts/ui-test.sh   # every UI test in the iOS Simulator, with the demo input (about 14 minutes)
```

`ui-test.sh` runs on the simulator named "iPhone 17"; pass a simulator's id to use another (`./scripts/ui-test.sh <id>`), or set `LOOP_SIMULATOR_NAME`. After the id, name what to run to run less: `create` or `analyze` for one mode's tests, or one or more test names.

On every push to `main` and every pull request, GitHub Actions runs the LoopCore tests on a hosted Mac (required) and builds the app and its UI tests for the simulator (informative: hosted runners can lag behind the iOS SDK the app needs). The UI tests run only locally.

## Launch arguments

- `-demoInput 1`: the app records from a built-in progression in place of the microphone.
- `-demoBars 4`: every loop is exactly four bars.
- `-demoProgression borrowed`: the demo plays C, F, Fm, C, which has a chord with a teaching card. The README's Analyze screenshots use it.
- `-inMemoryStore 1`: starts with no saved loops or patterns and keeps none.
- `-mutePlayback 1`: plays the loop silently (the UI tests pass it).
- `-mode create` or `-mode analyze`: opens the app in that mode, whichever it was last in.

## The analysis script

The analysis script is checked in. To rebuild it from a soundscape checkout beside this one, run `./scripts/build-core.sh` (needs Node 24).

## Scoring a shared loop in soundscape

A shared loop is a WAV and its labels as JSON in soundscape's ground-truth format. Once checked, the pair is a labelled recording that soundscape's loop evaluation can score: list it in a set's `index.json`.
