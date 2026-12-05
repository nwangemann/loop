# Loop

[![CI](https://github.com/nwangemann/loop/actions/workflows/ci.yml/badge.svg)](https://github.com/nwangemann/loop/actions/workflows/ci.yml)

A looper for your phone that tells you what you just played. Tap on the first beat to start a loop, tap again to close it, and it repeats while the app shows its chords with Roman numerals, its likely key and its tempo. A companion to [soundscape](https://github.com/nwangemann/soundscape), which does the same for whole audio files in the browser.

Status: an early build. One screen, one loop at a time; loops can be saved with their corrections. Follows the system's light or dark appearance and text size.

<p>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/playing-dark.png"><img src="docs/images/playing-light.png" alt="A four-bar loop of C, F, Fm, C playing: the ring of chords with the playhead on F, the key C major marked as a guess, 120 BPM, and the chord row with Roman numerals" width="300"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/card-dark.png"><img src="docs/images/card-light.png" alt="The chord sheet for Fm: iv borrowed from C minor, the chord picker, and the teaching card on borrowing a chord from the parallel key with its example progression" width="300"></picture>
</p>

Screenshots from the iOS Simulator with the built-in demo input (`-demoProgression borrowed`); they follow your light or dark setting.

## How it works

- **Recording.** The app listens from the moment it opens, so the audio before your first tap is already there. Each tap moves to the note start nearest it (within 60 ms), and the last 10 ms of the loop cross-fade into the sound just before its start, so the seam does not click.
- **Playback.** The loop is one buffer the audio engine repeats sample to sample. The big button becomes a ring of the loop's chords, with a playhead driven by the audio engine's own clock (less the output latency), so the chord lit up is the one you hear.
- **Analysis.** Runs on the phone, in two halves. Swift and Accelerate turn the sound into pitch-class energy and note-onset strength. soundscape's own TypeScript, bundled and run in JavaScriptCore, turns those into tempo, chords, key and numerals. The loop's length does much of the work: the tempo has to be one of a few values that fit whole bars, and the first beat is where the loop starts.

- **Breaks.** The app stops all audio when it leaves the screen, so it never listens unseen ([ADR 0002](docs/adr/0002-audio-stops-in-the-background.md)). A playing loop comes back from its start when you return, when a headphone change is over or the system's audio restarts, and after a call when iOS says to resume. If another app took the audio, Loop pauses and waits for a tap rather than stopping that app. A recording in progress is dropped with a message. Bluetooth headphones play the loop while the phone's own microphone listens.

Nothing is uploaded, and there are no network calls. A loop leaves the phone only when you share it ([ADR 0004](docs/adr/0004-sharing-a-loop.md)).

## What to expect from the analysis

Measured in soundscape on 1,260 loops of 2, 3, 4 and 8 bars cut from solo-guitar recordings and degraded to stand in for a phone microphone:

- Chords: about three quarters of the time right (major or minor).
- Tempo: right at the first reading 82% of the time, and one of the first two 94%. Tap the tempo for a menu of the loop's best readings (such as "60 BPM · 2 bars of 4" or "90 BPM · 3 bars of 4"); "Half time" and "Double time" reach readings outside it. Bar lines land right 91% of the time.
- Key: unreliable on short loops. Under 8 bars a loop often does not say which key it is in; at 8 bars the key or a close relative is found 91% of the time. So the app marks the key as a guess on loops under 8 bars, or when another key fits almost as well, and a tap on it names that other key. You can take that key in one tap, or choose any major or minor key; the numerals and teaching cards follow the key you set, and it stays when you change the tempo reading.

Not yet measured: recordings from a real phone in a real room, and instruments other than guitar.

## Corrections

When the app hears a chord wrong, tap it and set the right one: a root and a chord type (major, minor, 7, and more under "More"), or "No chord". The numerals and explanations follow, and if two of your chords fit a neighbouring key better, the app offers that key. Corrections stay when you change the tempo reading, and "Use detected chord" or "Use detected key" undoes them.

## Saved loops

While a loop plays, "Save" keeps it: the audio, the tempo reading and your corrections. "Loops" lists what you saved, newest first, with key, tempo and chords; tap one to play it and read it again as you left it, swipe left to delete it, swipe right or long-press to rename it (an empty name goes back to the key). Later corrections to a saved loop are kept too. Loops stay on the phone ([ADR 0003](docs/adr/0003-saved-loops.md)).

The share button (on the playing loop once saved, and on each row of the list) opens the system's share sheet with two files named after the loop, such as "C major 120 BPM 2026-12-04": the loop as a WAV, and its labels as JSON in soundscape's ground-truth format (key, tempo, bars, chords with numerals, with your corrections). A loop you have checked is then a labelled recording that soundscape's loop evaluation can score; list the pair in a set's `index.json`.

## Teaching cards

Tap a chord to see what it is doing in the key. A chord from outside the key (borrowed from the parallel minor, a secondary dominant, a chromatic or modal chord) is marked with a dot and opens soundscape's explanation of it, with a short lesson and an example progression. Chords that belong to the key have no card yet: the sheet just says so.

## Build and run

Built with Xcode 27 (the project format opens in Xcode 16 or later). Open `Loop.xcodeproj` and run the `Loop` scheme, or:

```sh
./scripts/check.sh     # core tests on the Mac, then a simulator build of the app and UI tests
./scripts/ui-test.sh   # UI tests in the iOS Simulator, with the demo input
```

To try it without a microphone, launch with `-demoInput 1`: the app records from a built-in progression. Add `-demoBars 4` to make every loop exactly four bars, and `-demoProgression borrowed` to play C, F, Fm, C, which has a chord with a teaching card. `-inMemoryStore 1` starts with no saved loops and keeps none. `-mutePlayback 1` plays the loop silently (the UI tests pass it).

On every push to `main` and every pull request, GitHub Actions runs the LoopCore tests on a hosted Mac (required) and builds the app and its UI tests for the simulator (informative: hosted runners can lag behind the iOS SDK the app needs). The UI tests run only locally.

`ui-test.sh` runs on the simulator named "iPhone 17"; pass a simulator's id to use another (`./scripts/ui-test.sh <id>`), or set `LOOP_SIMULATOR_NAME`.

The analysis script is checked in. To rebuild it from a soundscape checkout beside this one, run `./scripts/build-core.sh` (needs Node 24).

## Documentation

- [Architecture](docs/architecture.md)
- [Decisions](docs/adr/)
- [How it was built](docs/ai-workflow.md)

## License

MIT. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
