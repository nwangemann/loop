# 6. Saved patterns

- Status: accepted
- Date: 2026-12-05

## Context

A loop made in the play mode is not audio: it is a `PlayPattern`, a small value (tempo, meter, length, key, and up to four layers of hits on a grid) that the engine plays by synthesis. A player expects two things of it. What is on the pads should still be there when the app is opened again, without having been asked to save. And a pattern worth keeping should be kept by name, listed, opened and deleted, as loops are ([ADR 0003](0003-saved-loops.md)).

## Options

- **Kept patterns.** A record per pattern in the SwiftData store that already holds saved loops, or a folder of JSON files with code of our own to list, sort and name them.
- **What a record holds.** The pattern broken into stored fields and relationships (layers, steps, hits), or the pattern whole as JSON with a few fields beside it for the list.
- **The pattern in hand.** Written into the store as an unnamed record on every change, or as one file outside the store.

## Decision

- A new SwiftData model, `SavedPattern`, in the same container as `SavedLoop`: id, date, the player's name, the pattern as JSON (`PlayPattern` is `Codable`; a full pattern is a few kilobytes), and the tempo, length, meter and layer names the list shows without decoding anything. Adding a model to a store is a change SwiftData migrates by itself.
- The pattern is stored whole, not as fields. It is only ever read and written whole, the engine wants the value, and the same JSON is what an export would be.
- `PlayPattern.version` says which format the JSON is in. Reading goes through `PlayPattern.decoded`, which refuses a later version and makes everything else whole (`validated`): settings inside their ranges, every layer with one entry per step, no step over its limit, no note a layer cannot play. A damaged or hand-edited pattern can therefore not reach the engine with a grid of the wrong shape.
- Save keeps the pattern on the pads: as a new record the first time, and over that record afterwards. Opening a pattern, or starting a new one, replaces what is on the pads and can be undone; an undo that brings the earlier pattern back cuts its tie to the saved record, so saving it then makes a new record and never writes over the one that was opened.
- The pattern in hand is one JSON file, `working-pattern.json` beside the loops' audio, with the id of the saved pattern it belongs to. It is written a second after the last change and when the mode leaves the screen, and read when the app starts. It is not a record: it would otherwise be in the list, and it changes far more often than anything in the store.

## Consequences

- Stores written before this open as they are, with no patterns. This was checked by installing this build over one that had saved a loop.
- A field added to `PlayPattern` later needs a default when it is missing from older JSON, or a new `version` with a conversion; the synthesized decoding does not supply defaults by itself.
- Version 2 gave a hit two optional fields, `chance` and `ratchet`. They are optional in the JSON too: a hit without them writes no keys, and a version 1 pattern, which has none, reads as hits that always play once. It is written back as version 2. A build from before them refuses a version 2 pattern, as it should: it would play it wrong.
- Version 3 gave a synth layer an optional `motion`: a point of filter cutoff and resonance, or none, for each step. A layer with no points writes no key, and a pattern from version 1 or 2 reads as it always sounded. `validated` holds each point to the surface, makes the list as long as the pattern, and drops motion from a drum layer.
- Version 4 gave a layer an optional `echo` (its send, up to 1) and the pattern an optional `effects` (the echo's time in steps and its feedback, and the reverb). Neither key is written while it would say what a new pattern has, and a pattern from an earlier version reads as dry as it was. `validated` holds each to its range.
- Version 5 gave the pattern a second scene. A scene is the part of a loop that can differ between its two: every layer's steps and motion. Tempo, swing, meter, length, key, the layers themselves (sound, octave, volume, pan, mute, echo send) and the effects belong to the loop and are the same in both. `tracks` holds the scene on screen, as it always held the pattern, so every edit, the step editor, the motion surface and the bounce work on it unchanged; an optional `other` holds the other scene as a list of steps and motion, one entry for each layer, and an optional `scene` says which of the two `tracks` is (1 for B; absent for A). Showing the other scene exchanges `tracks`' steps and motion with `other`. A loop with one scene writes neither key, and a pattern from an earlier version reads as one scene, A. `validated` makes `other` whole as it does `tracks`, drops it unless it has an entry for every layer, and reads `scene` as A when there is no second scene. The alternatives were a list of whole patterns (which would let tempo, meter or layers differ between scenes, and the engine could then not change scene without a load) and a `scenes` list beside layers emptied of their steps (which would have changed what every edit and every older reader of `tracks` sees).
- Version 6 gave a synth layer an optional `transpose`, semitones from -12 to 12 that its notes sound above where they are written. None writes no key, and a pattern from an earlier version reads untransposed. `validated` holds it to its range and drops it from a drum layer. The same version widened `mode`: it now holds the name of any scale the pads can be laid out in (a mode or a pentatonic, as soundscape names them), where it held only "major" or "minor". A build from before would show no pads for a scale it does not know and would play a transposed layer at the wrong pitch, so it refuses version 6.
- Version 7 gave the pattern an optional `backing`: the id of a saved loop that plays under it, a volume and a mute. The audio is not copied into the pattern; it stays in the library, and a pattern whose loop is gone is opened without one. The same version lets `tempo` be a fraction, since a backed pattern has exactly the tempo that makes its pass as long as the loop. A build from before would play such a pattern without its loop and round nothing, so it would be harmless, but it would write the pattern back without the `backing`; it refuses version 7. A backing's optional `transpose` (semitones, -12 to 12) was added before version 7 shipped and is part of it; none writes no key.
- Patterns do not leave the device. Sharing one would be a new decision, like [ADR 0004](0004-sharing-a-loop.md).
- UI tests launch with `-inMemoryStore 1`, which also turns the working file off, so they start from an empty pattern and leave nothing behind.
