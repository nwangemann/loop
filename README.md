# Loop

[![CI](https://github.com/nwangemann/loop/actions/workflows/ci.yml/badge.svg)](https://github.com/nwangemann/loop/actions/workflows/ci.yml)

A loop-based sandbox for exploring music theory on a phone. Everything in it is a loop, and there are two ways to work with one:

- **Analyze** records a loop from the microphone and names what is in it: its chords with Roman numerals, its likely key and its tempo, with a teaching card for a chord from outside the key.
- **Create** builds a loop from drum and synth pads laid out in a key and scale you choose, with a step editor, generated rhythms and arpeggios. Every sound is synthesized on the phone.

The switch at the top of the screen chooses the mode, and each works on the other's loops: a pattern made in Create can be read in Analyze, and a loop recorded in Analyze can play under a pattern in Create, which takes its tempo and key. The music theory in both comes from [soundscape](https://github.com/nwangemann/soundscape), which does the same analysis for whole audio files in the browser.

Status: an early build. One loop at a time in each mode; loops and patterns can be saved. Analyze is measured on labelled recordings (see [what to expect](#what-to-expect-from-the-analysis)), not yet on a real phone in a real room. Create has been checked in the simulator and by tests, not yet by ear on a phone. Follows the system's light or dark appearance and text size.

<p>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/analyze-dark.png"><img src="docs/images/analyze-light.png" alt="A four-bar loop of C, F, Fm, C playing: the ring of chords with the playhead on the last C, the key C major marked as a guess, 120 BPM, and the chord row with Roman numerals" width="300"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/create-dark.png"><img src="docs/images/create-light.png" alt="Create with a one-bar pattern at 100 BPM in 4/4 playing: layers for drums, bass, keys and bell, each with its own colour; a ring with a dot for every hit in its layer's colour, the keys circle marked; and eight violet pads labelled C4 to C5 in C major, darker where the keys have hits" width="300"></picture>
</p>

Analyze and Create in the iOS Simulator, Analyze with the built-in demo input (`-demoProgression borrowed`); the screenshots follow your light or dark setting.

Nothing is uploaded, and there are no network calls. A loop leaves the phone only when you share it ([ADR 0004](docs/adr/0004-sharing-a-loop.md)).

## Analyze

Tap on the first beat to start a loop and tap again to close it. It repeats while the app shows its chords with Roman numerals, its likely key and its tempo.

### How it works

- **Recording.** Analyze listens from the moment it is on screen, so the audio before your first tap is already there. Each tap moves to the note start nearest it (within 60 ms), and the last 10 ms of the loop cross-fade into the sound just before its start, so the seam does not click.
- **Playback.** The loop is one buffer the audio engine repeats sample to sample. The big button becomes a ring of the loop's chords, with a playhead driven by the audio engine's own clock (less the output latency), so the chord lit up is the one you hear.
- **Analysis.** Runs on the phone, in two halves. Swift and Accelerate turn the sound into pitch-class energy and note-onset strength. soundscape's own TypeScript, bundled and run in JavaScriptCore, turns those into tempo, chords, key and numerals. The loop's length does much of the work: the tempo has to be one of a few values that fit whole bars, and the first beat is where the loop starts.

- **Breaks.** The app stops all audio when it leaves the screen, so it never listens unseen ([ADR 0002](docs/adr/0002-audio-stops-in-the-background.md)). A playing loop comes back from its start when you return, when a headphone change is over or the system's audio restarts, and after a call when iOS says to resume. If another app took the audio, Loop pauses and waits for a tap rather than stopping that app. A recording in progress is dropped with a message. Bluetooth headphones play the loop while the phone's own microphone listens.

### What to expect from the analysis

Measured in soundscape on 1,260 loops of 2, 3, 4 and 8 bars cut from solo-guitar recordings and degraded to stand in for a phone microphone:

- Chords: about three quarters of the time right (major or minor).
- Tempo: right at the first reading 82% of the time, and one of the first two 94%. Tap the tempo for a menu of the loop's best readings (such as "60 BPM · 2 bars of 4" or "90 BPM · 3 bars of 4"); "Half time" and "Double time" reach readings outside it. Bar lines land right 91% of the time.
- Key: unreliable on short loops. Under 8 bars a loop often does not say which key it is in; at 8 bars the key or a close relative is found 91% of the time. So the app marks the key as a guess on loops under 8 bars, or when another key fits almost as well, and a tap on it names that other key. You can take that key in one tap, or choose any major or minor key; the numerals and teaching cards follow the key you set, and it stays when you change the tempo reading.

Not yet measured: recordings from a real phone in a real room, and instruments other than guitar.

### Corrections

When the app hears a chord wrong, tap it and set the right one: a root and a chord type (major, minor, 7, and more under "More"), or "No chord". The numerals and explanations follow, and if two of your chords fit a neighbouring key better, the app offers that key. Corrections stay when you change the tempo reading, and "Use detected chord" or "Use detected key" undoes them.

### Saved loops

While a loop plays, "Save" keeps it: the audio, the tempo reading and your corrections. "Loops" lists what you saved, newest first, with key, tempo and chords; tap one to play it and read it again as you left it, swipe left to delete it, swipe right or long-press to rename it (an empty name goes back to the key). Later corrections to a saved loop are kept too. Loops stay on the phone ([ADR 0003](docs/adr/0003-saved-loops.md)).

The share button (on the playing loop once saved, and on each row of the list) opens the system's share sheet with two files named after the loop, such as "C major 120 BPM 2026-12-04": the loop as a WAV, and its labels as JSON in soundscape's ground-truth format (key, tempo, bars, chords with numerals, with your corrections). A loop you have checked is then a labelled recording that soundscape's loop evaluation can score; list the pair in a set's `index.json`.

### Teaching cards

<p>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/card-dark.png"><img src="docs/images/card-light.png" alt="The chord sheet for Fm: iv borrowed from C minor, the chord picker, and the teaching card on borrowing a chord from the parallel key with its example progression" width="300"></picture>
</p>

Tap a chord to see what it is doing in the key. A chord from outside the key (borrowed from the parallel minor, a secondary dominant, a chromatic or modal chord) is marked with a dot and opens soundscape's explanation of it, with a short lesson and an example progression. Chords that belong to the key have no card yet: the sheet just says so.

## Create

Tap a pad to start a loop and keep tapping to add to it. Create needs no microphone: every sound is made on the phone as it plays, and the app ships no audio files ([ADR 0005](docs/adr/0005-synthesized-play-engine.md)).

- **Pads.** Tap a pad and the loop starts with that hit on its first step; later taps land on the step nearest what you were hearing. A pad sounds as your finger lands, louder nearer its top. The ring shows the loop going round with a dot for every hit.
- **The loop.** Tempo from 60 to 200 BPM, swing, 1 to 8 bars, and a meter of 4/4, 3/4, 6/8, 5/4 or 7/8, all changeable while it plays. A longer loop repeats what you played; a new meter empties the loop, after asking. A metronome clicks on the beat.
- **Layers.** The drums, and up to three synth layers: a bass, keys and a lead, each with mute, volume and a choice of twelve sounds, from a plucked saw to an FM bell. The drums have three kits: Classic, Tight and Deep. A synth layer's pads are eight notes of a scale you choose (any of the seven modes, or a major or minor pentatonic, on any note), from an octave you choose; hold a pad and the note is as long as you held it.
- **Repeat.** Turn it on and a held pad plays again and again in time: every sixteenth, eighth or quarter. On a synth layer, hold several pads and their notes are played one at a time as an arpeggio (up, down, up and down, shuffled, or in the order you pressed them), over one to three octaves. Touch and hold Repeat for these settings. What it plays goes into the loop as you heard it.
- **Step editor.** "Edit steps", in a layer's settings, shows the layer as a grid: a row for each pad, a column for each step, a bar at a time. Tap a step to turn it on or off; drag up or down on it to make it louder or softer. Hold a step to give it a chance of playing (so the loop is not the same every time round) or to make it sound two, three or four times in the step.
- **Fill and Evolve.** In the step editor, Fill writes a pad as an even rhythm, so many hits to the bar, shifted as you like; Evolve changes the layer a little each time you press it. Both undo.
- **Motion.** "Motion", in a synth layer's settings, swaps the pads for a surface: left to right opens the sound's filter, bottom to top makes it ring. The sound follows your finger at once. While the loop plays with Record on, the sweep is kept, step by step, and played back on every pass; hold still and it stays where you are. Undo takes back a sweep, and Erase then a touch on the surface clears it.
- **Transpose.** A synth layer's settings can move everything it plays up or down by semitones, up to an octave. The notes you played stay as you played them; set it back to 0 and the part is as it was.
- **Backing loop.** "Backing loop" in the pattern menu puts a loop you recorded and saved in Analyze under the pattern. The pattern takes the loop's length and tempo and the pads its key, so what you tap lands in time and in key with what you played into the microphone. The loop has its own volume and mute, and the tempo, length and meter stay the loop's until you remove it. It can be transposed by semitones, up to an octave either way, and the pads' key follows it.
- **Textures.** The last two sounds, Wind and Drone, are played on that surface, not the pads: hold a finger on it and the layer sounds until you lift it, and moving the finger sweeps it. The note and the sweep both go into the loop.
- **Scenes.** A loop has two scenes, A and B, and the button beside the ring changes between them. Each has its own notes and motion on the same layers, at the same tempo and in the same key; B starts as a copy of A, ready to be varied. The pads show the new scene at once, and the loop takes it up when it next comes round, never in the middle of a bar. Both are saved with the pattern. "Read it in Analyze" sends the scene on screen.
- **Echo and reverb.** Each layer has an Echo slider in its settings: how much of it goes to an echo that keeps time with the loop. "Effects", in the pattern menu, sets how far apart the echoes are (two, three or four steps), how long they go on, and how much reverb is on the whole loop. A pattern read in Analyze has both in it.
- **Undo, erase, record.** Undo goes back up to fifty edits. Hold Erase and tap a pad to clear it, or tap Erase twice to empty the layer. With Record off the pads only sound.
- **Keeping it.** The pattern on the pads is still there next time. "Save" keeps it in a list of patterns to open, rename and delete ([ADR 0006](docs/adr/0006-saved-patterns.md)).
- **Read it in Analyze.** Sends the pattern to Analyze as a loop, where it is named like any other (key, chords, at the tempo you made it) and can be saved and shared. A pattern of drums alone is still given a key and chords: the analysis expects harmony.

## Build and run

Built with Xcode 27 (the project format opens in Xcode 16 or later). Open `Loop.xcodeproj` and run the `Loop` scheme, or:

```sh
./scripts/check.sh     # core tests on the Mac, then a simulator build of the app and UI tests
./scripts/ui-test.sh   # every UI test in the iOS Simulator, with the demo input (about 14 minutes)
```

To try it without a microphone, launch with `-demoInput 1`: the app records from a built-in progression. Add `-demoBars 4` to make every loop exactly four bars, and `-demoProgression borrowed` to play C, F, Fm, C, which has a chord with a teaching card. `-inMemoryStore 1` starts with no saved loops or patterns and keeps none. `-mutePlayback 1` plays the loop silently (the UI tests pass it). `-mode create` or `-mode analyze` opens the app in that mode, whichever it was last in.

On every push to `main` and every pull request, GitHub Actions runs the LoopCore tests on a hosted Mac (required) and builds the app and its UI tests for the simulator (informative: hosted runners can lag behind the iOS SDK the app needs). The UI tests run only locally.

`ui-test.sh` runs on the simulator named "iPhone 17"; pass a simulator's id to use another (`./scripts/ui-test.sh <id>`), or set `LOOP_SIMULATOR_NAME`. After the id, name what to run to run less: `create` or `analyze` for one mode's tests, or one or more test names.

The analysis script is checked in. To rebuild it from a soundscape checkout beside this one, run `./scripts/build-core.sh` (needs Node 24).

## Documentation

- [Architecture](docs/architecture.md)
- [Decisions](docs/adr/)
- [How it was built](docs/ai-workflow.md)

## License

MIT. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
