# Changelog

## Unreleased

- UI tests (`LoopUITests`, run with `scripts/ui-test.sh`) record a demo loop and check its tempo, key and chords, half and double time, and clearing it. `-demoBars N` fixes the demo loop's length; each chord chip has its own accessibility element.
- First build: a single screen that records a loop between two taps, plays it back without a gap and shows its chords with Roman numerals, key and tempo, with half-time and double-time controls. The analysis runs on the device: signal features in Swift, soundscape's theory code in JavaScriptCore ([ADR 0001](docs/adr/0001-native-signal-shared-theory.md)). A 16-second loop is analysed in about 45 ms on an Apple M1 Pro. A demo input (`-demoInput 1`) stands in for the microphone.
