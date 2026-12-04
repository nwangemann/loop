# 4. Sharing a loop

- Status: accepted
- Date: 2026-12-04

## Context

Saved loops are WAV files on the phone ([ADR 0003](0003-saved-loops.md)). Two uses need them off it: the player wants to keep or send a loop, and real phone recordings are what the analysis has not yet been measured on. A loop whose key, tempo and chords the player has checked or corrected is a labelled recording, the input soundscape's loop evaluation (`npm run eval:loops`) scores. That evaluation reads a set folder of WAV files (16-bit PCM or 32-bit float) with one ground-truth JSON per recording.

Until now the project's rule was that audio never leaves the device.

## Decision

- A loop leaves the device only through the system share sheet, at the player's request: a share button on a saved loop in the list, and on the playing loop once it is saved. The app makes no network calls and sends nothing by itself; where the files go (AirDrop, Files, Mail) is the player's choice in the system's own sheet.
- The rule in `AGENTS.md` becomes: audio leaves the device only when the person shares it; no network calls.
- A share is two files in a temporary folder, named from the loop's summary ("C major 120 BPM 2026-12-04"): the loop as it is stored (mono 32-bit float WAV), and beside it a `.json` of labels in soundscape's ground-truth shape (key, tempo, beats per bar, beats, bar lines, chords with Harte labels and numerals). The analysis script builds the labels, from the analysis with the player's corrections, so nothing about the theory is spelled in Swift. The saved record keeps the latest labels, so sharing needs no analysis.

## Consequences

- The privacy statement changes from "nothing leaves the phone" to "nothing leaves the phone unless you share it".
- Shared loops can be added to a soundscape set by hand (copy the pair, list it in the set's `index.json`) and scored with the measured loops.
- Labels reflect the analysis as the player left it. An uncorrected loop exports the app's own guesses as labels; only loops the player has checked are worth scoring.
