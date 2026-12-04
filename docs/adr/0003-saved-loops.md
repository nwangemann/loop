# 3. Saved loops

- Status: accepted
- Date: 2026-12-04

## Context

Corrections (a key or chords the player set) are only worth making if they last. A saved loop has to come back as it was left: the same audio, the same tempo reading, the same corrections. Loops are megabytes of audio (a 16-second loop at 48 kHz is about 3 MB as 32-bit float). The analysis script changes as soundscape improves.

## Options

- **Where the records live.** SwiftData (a system framework, no dependency), Core Data, or JSON files beside the audio. SwiftData gives a sorted, queryable list with no code of our own for it.
- **Where the audio lives.** In the store as external storage, or as plain files the store points to. Files keep the store small and can be handed to the share sheet as they are.
- **What is kept of the analysis.** The analysis JSON, or only what is needed to rebuild it: the audio, the chosen reading (beats, beats per bar) and the corrections.

## Decision

- SwiftData holds one `SavedLoop` record per loop: id, date, file name, length, the reading, the corrections (JSON of `Corrections`), and the key name, tempo and chord names the list shows without analysing anything.
- The audio is a mono WAV of 32-bit float samples at the loop's own rate, in `Application Support/Loops`, named by the record's id. `LoopFile` writes and reads it; a round trip is sample for sample.
- The analysis is not stored. Opening a loop recomputes the features and runs the theory twice (once to list the readings, once with the saved reading and corrections), which takes tens of milliseconds. So a newer analysis script re-reads old loops with its own improvements, and corrections apply to them the same way they apply to a fresh loop.

## Consequences

- No migration of stored analyses is ever needed; the list's summary can be a version behind until the loop is opened, which rewrites it.
- Deleting a record must delete its file; `LoopLibrary.delete` does both.
- The WAV files are ready for export (sharing a loop is a separate decision).
- Fields added to `SavedLoop` later must be optional or have a default, so existing stores migrate on their own (the player's name for a loop, `name`, was added this way and checked against a store written before it).
- UI tests launch with `-inMemoryStore 1`: an empty in-memory store and a scratch folder, so they never see or leave saved loops.
