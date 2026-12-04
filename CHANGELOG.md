# Changelog

## Unreleased

- Teaching cards: tapping a chord opens a sheet with its numeral in the key and, for a chord from outside the key, soundscape's explanation and teaching card (title, lesson and example progression). Such chords carry a dot in the chord row. The key's disclosure adds soundscape's sentence about the key. A second demo progression (`-demoProgression borrowed`, C F Fm C) exercises it.
- Tempo readings: tapping the tempo opens a menu of the loop's four best readings, such as "60 BPM · 2 bars of 4" or "90 BPM · 4 bars of 3", with the current one ticked. Choosing one re-reads the chords and numerals on that grid.
- Key as a suggestion: on loops under 8 bars, or when soundscape rates the key low-confidence, the key is greyed with a short reason, and a tap shows the key that fits almost as well ("Could also be A minor (the relative minor, with the same notes)"). The analysis bundle grows to 67 KB with the rival, the confidence flag and soundscape's explanations.
- Loop ring: the main button shows the loop as a circle of its chords, with the sounding one lit and a playhead that follows the audio engine's sample position instead of the wall clock. VoiceOver reads the sounding chord as the button's value.
- UI tests (`LoopUITests`, run with `scripts/ui-test.sh`) record a demo loop and check its tempo, key and chords, half and double time, and clearing it. `-demoBars N` fixes the demo loop's length; each chord chip has its own accessibility element.
- First build: a single screen that records a loop between two taps, plays it back without a gap and shows its chords with Roman numerals, key and tempo, with half-time and double-time controls. The analysis runs on the device: signal features in Swift, soundscape's theory code in JavaScriptCore ([ADR 0001](docs/adr/0001-native-signal-shared-theory.md)). A 16-second loop is analysed in about 45 ms on an Apple M1 Pro. A demo input (`-demoInput 1`) stands in for the microphone.
