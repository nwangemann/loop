# Changelog

## Unreleased

- Create mode's layer colours reach the rest of a layer's screens: the steps in the step editor are lit in the layer's colour, the dot on the motion surface is that colour, and a layer's settings (its mute switch, volume and echo sliders, and buttons) and the step editor's buttons take it as well, where they used the accent colour. The README's Create screenshots show the colours.

- Create mode's ring answers the pads: each tap sends a ripple in the layer's colour from the tap's place on its layer's circle (the step it was written to, or with Record off where the loop is being heard), stronger for a harder tap, and a dot that sounds is brightest at once and fades over a quarter of a second with a halo round it, where it used to switch on and off. With Reduce Motion on there are no ripples. Ripples show while the loop is playing.

- Create mode's pads answer a touch: a glow in the layer's colour blooms from where the finger landed and fades in about a fifth of a second, brighter the harder the pad was played, the pad throws its colour round itself for a touch and while the loop sounds it, and each touch is a light tap in the hand, firmer for a louder note.

- Create mode's pads are tinted glass in the colour of the layer that has them: a pad with hits in the loop holds more of the colour, and one that is touched or sounding all of it. On iOS 26 and later the face is the system's glass, which also answers a touch; on iOS 18 it is a tinted material with a lit edge. The pads no longer use the accent colour.

- Create mode's ring is in the layers' colours: a layer's dots are the colour of its chip, strongest for the layer that has the pads, fainter for the others and faintest for a muted layer, and each brightens in its own colour as it sounds. A muted layer's dots no longer light. A faint line marks where the pads' layer goes round, before its first hit.

- Create mode's layers have colours. A layer's chip carries the colour of its sound's family: drums amber, bass blue, keys violet, lead magenta, pad green, texture cyan, so a bass is blue in whichever layer it sits. A second layer of the same family takes a shade nearer the text colour. The accent colour now marks only the transport, Record and Erase.

- The modes are renamed, and the app is described as what it now is: a loop-based sandbox for exploring music theory, by analysing recorded loops and by building loops from pads. Listen is now **Analyze** and Play is now **Create**, on the mode switch, in "Read it in Analyze" and throughout the documentation; the entries below use the new names. The launch argument is `-mode analyze` or `-mode create`, and a mode remembered under its old name still opens. `ui-test.sh` takes `analyze` or `create`, the UI test classes are `AnalyzeModeUITests` and `CreateModeUITests`, and Create's accessibility identifiers begin `create-`. The microphone prompt says that Analyze records while it is on screen. Create's types in the code keep the prefix `Play…`.

- Create mode's backing loop can be transposed: a Transpose stepper in the Backing loop sheet moves the recorded loop up or down by semitones, up to an octave, without changing its length, and the pads' key moves with it. The shift is worked out once when it is chosen, not while the loop plays; the loop carries on at its old pitch for the moment that takes. It is saved with the pattern.

- Create mode's backing loop: "Backing loop" in the pattern menu lists the loops saved in Analyze, and a tap puts one under the pattern. The pattern takes the length and the exact tempo that make one pass as long as the loop, the pads take the loop's key, and an empty pattern takes its meter; tempo, length and meter then stand still until the loop is removed. The loop has its own volume and mute, starts and stops with the pattern, and is saved with it (by reference: the audio stays in the library, and a pattern whose loop has been deleted opens without one and says so). "Read it in Analyze" reads the pattern and the loop together. Saved patterns are now format version 7; older ones open as they were. In LoopCore the engine plays one pass of the audio to one pass of the pattern at any tempo (`PlayEngine.setBacking`, `PlayRenderer.loadBacking`).

- Create mode's transpose: a synth layer's settings have a Transpose stepper, up to an octave either way in semitones. It moves what the layer sounds, at once and while the loop plays; the notes written in the loop are untouched, so setting it back to 0 gives the part back. The pads are named for what is heard. Saved patterns are now format version 6; older ones open as they were.

- Create mode's pads can be laid out in more scales: the seven modes (major, dorian, phrygian, lydian, mixolydian, minor, locrian) and the major and minor pentatonic, on any note. The key menu has a Scale row and the twelve tonics of the scale in use. A pentatonic has five notes, so eight pads reach past the octave. The scales and their spelling come from soundscape.

- Create mode's textures: two sounds to hold and sweep, Wind (filtered noise) and Drone (slow saws on the key's first note), at the end of a synth layer's Sound menu. A layer with one has the surface in its pads' place: a finger on it sounds the layer for as long as it stays, and moving it opens the filter and makes it ring. A touch starts a stopped loop, and with Record on both the held note and the sweep are kept. They are sounds of the synth layer, so saved patterns are unchanged.

- Create mode's synth has an FM voice: a sine whose phase a second sine moves, brightest at the start of a note and when the pad is hit hard. Two sounds use it, E-piano and Bell, making ten. A high note gets less of it, so it does not alias.

- Create mode has more sounds. The drums have three kits (Classic, Tight, Deep), chosen under "Kit" in the drum layer's settings; every kit keeps the pads in the same order, so a loop still makes sense on another kit. Synth layers have three more sounds (Sub, Organ, Strings), eight in all, and "Sound" is now a menu. All are parameter tables for the same two voices; saved patterns are unchanged.

- Create mode's scenes: a loop holds two, A and B, changed with the button beside the ring. A scene is every layer's steps and motion; tempo, meter, length, key, the layers' sounds and the effects are the loop's and shared. B starts as a copy of A. The screen changes at once, and the pads, the step editor, the motion surface, Erase and "Read it in Analyze" all work on the scene on screen; a loop that is going round changes on the first frame of its next pass, and a stopped one at once. Changing scene is not an edit, so undo does not step through it, but undoing an edit brings back the scene it was made in. Saved patterns are now format version 5; older ones open as they were, with one scene.

- Create mode's echo and reverb. Each layer's settings have an Echo slider, its send to an echo timed in steps, so it stays in time at any tempo. "Effects" in the pattern menu sets the echo's time (2, 3 or 4 steps) and tail, and a reverb on the whole loop. Both are saved with the pattern, undo covers them, and a pattern sent to Analyze is rendered with them. Saved patterns are now format version 4; older ones open as they were. Changing the meter no longer puts the key back to C major.

- Create mode's motion: "Motion" in a synth layer's settings swaps the pads for a surface that sweeps the layer's filter, cutoff from left to right and resonance from bottom to top. The sound follows the finger; with Record on and the loop playing, the sweep is written to the steps that pass under it and played back on every pass, moving in a straight line between recorded steps. One undo takes back one sweep, and Erase then a touch clears a layer's motion. Saved patterns are now format version 3; older ones open as they were.

- Create mode's chance, ratchets, Fill and Evolve, all in the step editor. Hold a step to give its hit a chance of playing (25, 50 or 75 in a hundred) or to make it sound two, three or four times within the step. Fill writes one pad as an even rhythm, so many hits to the bar, shifted as wanted; Evolve changes a layer a little at each press. Saved patterns are now format version 2; older ones open as they were.

- Create mode's step editor: "Edit steps" in a layer's settings opens the layer as a grid, a row for each pad or note and a column for each step, one bar at a time. A tap turns a step on or off and a drag up or down on a step makes it louder or softer. It works while the loop plays, and undo covers it.

- Create mode's Repeat, in the row above the pads: with it on, a held pad plays again and again on the grid (every sixteenth, eighth or quarter), and on a synth layer the held notes are played one at a time as an arpeggio (up, down, up and down, shuffled, or as played, over one to three octaves). A tap turns it on and off and a long press opens its settings; each layer has its own. With Record on the notes are written into the loop exactly as they sounded, and one undo takes back a whole hold.

- Create mode is documented: a section and screenshots in the README, and [ADR 0005](docs/adr/0005-synthesized-play-engine.md) on why its sound is synthesized and its engine is our own.

- "Read it in Analyze" sends a pattern to Analyze as a loop, where it is named (key, chords, at the tempo it was made at) and can be saved and shared like a recorded one. Save, Patterns and Read it are in one menu in Create's settings row, which now fits a small phone.

- Create mode keeps its patterns. The pattern on the pads is still there the next time the app opens. Save keeps it by name in a list of patterns, from which one can be opened, renamed, deleted, or a new one started ([ADR 0006](docs/adr/0006-saved-patterns.md)).

- Create mode's undo, erase and record, in a row above the pads. Undo goes back up to fifty edits, one at a time, while the loop plays. Erase held with a pad tapped clears that pad; tapped, it clears the next pad tapped, and tapped twice it empties the layer. With Record off the pads only sound.

- Create mode's layers and synth pads: add up to three synth layers to the drums (a bass, keys, a lead), each with its own hits, mute, volume and sound (Pluck, Bass, Lead, Pad, Keys). A synth layer's pads are the eight notes of the loop's key from the layer's octave; choose any major or minor key, and move the octave from 1 to 6. A held pad writes a note as long as it was held.

- Create mode's loop settings, in a row above the ring: tempo (60 to 200 BPM, by button or slider) and swing, length (1, 2, 4 or 8 bars; a longer loop repeats what was played), meter (4/4, 3/4, 6/8, 5/4, 7/8; changing it empties the loop, after asking) and a metronome. All change while the loop plays.

- Create mode's first screen: eight drum pads that sound on touch, louder nearer the top; the first tap starts a one-bar loop with that hit on its first step, and later taps land on the nearest step. A ring shows the loop going round with a dot for each hit, and its centre starts and stops it. Pads light as the loop plays them.

- A mode switch at the top of the screen: Analyze (the app so far) and Create. Each mode keeps its state while the other is on screen and only the one on screen runs audio. Create's audio engine starts and survives the background, interruptions and a media services reset. `-mode create` opens the app in Create.

- Watching for interruptions, media services resets and route changes moves from `RecorderModel` into `AudioBreaks`, so a second mode can share it. `LoopEngine` sets its session category on every resume. No change in behaviour.

- Create mode's bounce, in LoopCore: `PlayBounce.render` gives a pattern as one seamless loop of audio, which the analysis reads (a test checks tempo, key and chords). `scripts/audition.sh` writes every drum, every synth patch and a demo loop as WAV files to listen to.

- Create mode's editing, in LoopCore: edits that return a new `PlayPattern` (add, remove, clear, resize), `PlayPattern.commands(from:to:)` to bring the engine's copy up to date, and `PlayGrid.place` to find the step a tap belongs to.

- Create mode's synth, in LoopCore: `SynthVoice` (band-limited oscillators, a filter that opens with each note, an ADSR envelope) and five `SynthPatch`es. A synth layer has six voices; the engine holds notes played by hand and times the sequenced ones.

- Create mode's audio node, in LoopCore: `PlayRenderer` shares the engine between the audio thread, which never waits, and the main thread, which queues commands and reads a `PlayClock`. `sourceNode()` plays it through `AVAudioEngine`. A test holds its rendering speed.

- Create mode's sequencer, in LoopCore: `PlayEngine` fires a pattern's hits on their exact frames, repeats the loop sample for sample, takes live changes as `PlayCommand`s, and keeps a hand-played hit from sounding twice.

- Create mode's drum sounds, in LoopCore: `DrumVoice` synthesizes each drum from a tone and filtered noise, and the Classic `DrumKit` is eight patches for it (kick, snare, two hats, clap, two toms, cowbell). No sound files.

- First piece of Create mode (a loop made by playing pads): `PlayPattern` and `PlayTiming` in LoopCore, the pattern as a value and its steps placed on whole frames. Nothing in the app uses them yet.

- Interruptions: when one ends without iOS saying to resume (another app started playing), Loop no longer takes the audio back. It pauses with "Paused. Tap to resume" and waits for a tap or for the app to come back to the screen. Debug builds can post fake interruptions for the UI tests.

- The ring lays out its chord names once per analysis instead of on every frame (they are now `Canvas` symbols), taking text layout out of the 60 Hz drawing loop.

- Analysis reruns move from `RecorderModel` into `LoopReading` in LoopCore, with tests: requests run in the order asked, the latest wins (a superseded request is skipped or its result dropped), a saved loop opens in two passes with only the second kept, and chord fixes hold across readings. Before, each rerun was its own task and their order rested on the buttons being disabled while one ran. A saved loop no longer briefly shows soundscape's own reading before its saved one.

- Continuous integration: GitHub Actions runs the LoopCore tests on every push to `main` and every pull request, and builds the app for the simulator as a non-blocking job. Status badge in the README.

- The ring redraws at most 60 times a second, and pauses under the Loops sheet and while the app is not active: about half the drawing on ProMotion iPhones while a loop plays.

- Opening a saved loop writes its record once, from the saved reading, instead of first writing soundscape's own reading and then the saved one. A debug log line (`library` category) notes each write.

- `-mutePlayback 1` plays the loop at zero volume; every UI test launches with it, so a run no longer sounds on the Mac.

- Half time and Double time are greyed out when they cannot apply (half time on an odd beat count, double time past 128 beats), where before they stayed enabled and did nothing. The rule is `LoopAnalysis.beatCount(scaledBy:)` in LoopCore, with tests.

- Start-up failures can be retried: when the microphone is refused, or the audio or the analysis script does not start, a tap on the loop button tries start-up again instead of clearing to a screen that cannot record (before, a refused microphone led to "That loop was too short to hear", and a missing script to "Listening to the loop…" for ever). A refused microphone also gets an Open Settings button. Start-up is tried again when the app comes back to the screen.

- Faster features: the loop is downsampled once and then tiled, not tiled and then downsampled (the filter wraps across the seam, so the result is the same, matched to soundscape `loopFeatures`). 35 ms → 25 ms for a 16-second loop on an M1 Pro (optimised build).

- Three-bar loops: the analysis (soundscape `5f14956`) reads loops of 3 bars, so C G Am in three bars of 4 reads as 3 bars at the tempo played instead of 4 bars of 3. On soundscape's loop evaluation (GuitarSet, phone condition) 3-bar loops' bar lines go from 31% to 87% right; 2 and 4-bar loops lose a few points. A four-bar loop's tempo menu now offers "90 BPM · 3 bars of 4" where it offered "4 bars of 3".

- The Save button's label style applies the system styles instead of calling their `makeBody`, which read the environment outside a view and logged a SwiftUI runtime warning on every loop.

- Bluetooth headphones and media services resets: the loop plays on Bluetooth (A2DP) headphones while the phone's own microphone listens; the hands-free profile is not used, because its microphone is telephone quality. When the system's audio server restarts, the app builds a new audio engine and player, sets the session up again and plays the loop from its start; a recording in progress is dropped, as in any break. Debug builds take the Darwin notification `app.loop.Loop.resetMediaServices` as a reset, so a test can produce one.

- Renaming saved loops: swipe a row of Loops to the right, or long-press it, and choose Rename. The name heads the row (the key stays beside the chords) and names the shared files; an empty name goes back to the key. `LoopName` in `LoopCore` cleans names and builds the share name. Loops saved before this update keep working.

- Chord spelling: roots out of the key are spelled as their Roman numerals spell them, in the analysis, the chord picker and the teaching cards' examples. In C major the picker and a borrowed chord now read Eb, Ab and Bb (not D#, G#, A#), Db for ♭II and F# for ♯IV; in A minor, G#° and Bb. Uses soundscape's `rootFlats`, the rule its own chord timeline and chord editor follow.

- Error logging: failures that were silent go to the unified log (`Log`, subsystem `app.loop.Loop`, categories `audio`, `analysis`, `library`). A save that fails, later changes that cannot be written, and a saved loop whose audio cannot be read are now said on screen without stopping the playing loop; a failed save no longer replaces the screen with an error. A save that fails halfway leaves neither a record nor a file behind. The analysis script failing to load has its own message instead of "The audio could not start". The chord row is now its own view, observing a `Playhead`, so the key and tempo menus are not rebuilt while open when the sounding chord changes; that rebuild could lose a choice from the key menu.

- Polish: an analysis that finishes after its loop was cleared or replaced is dropped, so it can no longer show on the next loop or be written to that loop's saved record. `CaptureBuffer` is a ring allocated once, so the audio thread never allocates or moves held audio, and it has tests of its own, including reads across the wrap. The chord row redraws only when the sounding chord changes, not 20 times a second; the share buttons no longer touch files on every render; deleting a saved loop also removes its shared copy. `AnalysisPanel` has its own file. The microphone prompt now says what the app does: it listens while open, and audio leaves the phone only when shared. `ui-test.sh` runs on a simulator by name unless given an id.

- Sharing a loop: a share button on the saved playing loop and on each row of Loops opens the system's share sheet with the loop as a WAV and its labels as JSON in soundscape's ground-truth format, both named after the loop ("C major 120 BPM 2026-12-04"). The labels carry the corrections, so a checked loop can be scored by soundscape's loop evaluation. The project rule becomes "audio leaves the device only when the person shares it" ([ADR 0004](docs/adr/0004-sharing-a-loop.md)). Once saved, the Save button shrinks to a tick.

- Saved loops: "Save" keeps the playing loop as a WAV with its tempo reading and corrections (SwiftData for the records, [ADR 0003](docs/adr/0003-saved-loops.md)); "Loops" lists them newest first with key, tempo and chords, opens one to play and re-read it as it was left, and deletes with a swipe. Corrections made after saving are kept. `LoopFile` writes and reads loops sample for sample. `-inMemoryStore 1` gives UI tests an empty store.

- Chord correction: the chord sheet gains a picker (root, then major, minor, 7 or another quality, or no chord) above the teaching card, a Done button, and "Use detected chord". A corrected chord is underlined in the chord row; the numerals, explanations and cards follow it, and it holds across tempo readings. Two corrected chords that fit a neighbouring key better bring up "Your chords fit G major better" with a button to take it. Equal neighbouring chords share one numeral.
- Key correction: the key's details offer "Use A minor" (its rival), a menu of every major and minor key, and "Use detected key". The key you set is marked "Set by you", is no longer shown as a guess, holds across Half time, Double time and the tempo menu, and the numerals and teaching cards are counted from it. Corrections are applied inside the analysis script with soundscape's correction functions.
- App icon (the loop ring with one chord lit, drawn by `scripts/make-icon.swift`), a launch screen in the app's background colour, light appearance alongside dark, and large text: the screen scrolls when it no longer fits, and the ring's names and the chord chips stop growing at the first accessibility size.
- Interruptions and routes: audio stops in the background and comes back on return; a call, another app's audio or a headphone change stops it and it restarts when the break ends. A playing loop resumes from its start; a recording in progress is dropped with "Recording was interrupted" ([ADR 0002](docs/adr/0002-audio-stops-in-the-background.md)).
- Teaching cards: tapping a chord opens a sheet with its numeral in the key and, for a chord from outside the key, soundscape's explanation and teaching card (title, lesson and example progression). Such chords carry a dot in the chord row. The key's disclosure adds soundscape's sentence about the key. A second demo progression (`-demoProgression borrowed`, C F Fm C) exercises it.
- Tempo readings: tapping the tempo opens a menu of the loop's four best readings, such as "60 BPM · 2 bars of 4" or "90 BPM · 4 bars of 3", with the current one ticked. Choosing one re-reads the chords and numerals on that grid.
- Key as a suggestion: on loops under 8 bars, or when soundscape rates the key low-confidence, the key is greyed with a short reason, and a tap shows the key that fits almost as well ("Could also be A minor (the relative minor, with the same notes)"). The analysis bundle grows to 67 KB with the rival, the confidence flag and soundscape's explanations.
- Loop ring: the main button shows the loop as a circle of its chords, with the sounding one lit and a playhead that follows the audio engine's sample position instead of the wall clock. VoiceOver reads the sounding chord as the button's value.
- UI tests (`LoopUITests`, run with `scripts/ui-test.sh`) record a demo loop and check its tempo, key and chords, half and double time, and clearing it. `-demoBars N` fixes the demo loop's length; each chord chip has its own accessibility element.
- First build: a single screen that records a loop between two taps, plays it back without a gap and shows its chords with Roman numerals, key and tempo, with half-time and double-time controls. The analysis runs on the device: signal features in Swift, soundscape's theory code in JavaScriptCore ([ADR 0001](docs/adr/0001-native-signal-shared-theory.md)). A 16-second loop is analysed in about 45 ms on an Apple M1 Pro. A demo input (`-demoInput 1`) stands in for the microphone.
