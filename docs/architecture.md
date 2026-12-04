# Architecture

## Layers

- `Loop/`: the app. `RecorderView` is the one screen, with `LoopRing` (the loop drawn as a circle of chords with a playhead) as its main button, `AnalysisPanel` (key, tempo, chord row and the reading controls) below it, and `ChordSheet` (what one chord is doing, with its teaching card) opened from the chord row; `RecorderModel` holds its state (idle, recording, looping) and runs the analysis; `LoopEngine` owns the audio session and engine; `LoopLibrary` and `SavedLoop` keep saved loops, listed by `LoopsList`.
- `LoopUITests/`: UI tests that drive the app in the simulator with the demo input (see below).
- `LoopCore/`: a Swift package with everything that is not UI. It builds and tests on the Mac.
- `scripts/`: `check.sh` (core tests, and a simulator build of the app and its UI tests), `ui-test.sh` (runs the UI tests in the simulator), `build-core.sh` (bundles soundscape's analysis into `loopcore.js` and writes the parity fixtures), `core-entry.ts` and `make-fixtures.ts` (what it runs), `make-icon.swift` (draws the 1024-point app icon with Core Graphics: `swift scripts/make-icon.swift Loop/Assets.xcassets/AppIcon.appiconset/icon-1024.png`).

## Appearance and text size

The app follows the system's light or dark appearance. Colours come from the asset catalog (`Background`, `LaunchBackground`, `AccentColor`) or are the primary colour at an opacity, so the ring, chips and panels work on both. The screen scrolls when large text no longer fits it. The ring's chord names and the chord chips stop growing at the first accessibility size, because they share fixed space; the Half time and Double time row stacks instead of breaking its words. Everything else scales freely.

## From tap to chords

1. **Listening.** While the screen is up, a tap on the engine's input node appends microphone audio to `CaptureBuffer`: a ring of the last two minutes, allocated once at its full size and stamped with the audio clock. Appending copies the chunk in under a lock and never allocates or moves the audio already held, so the audio thread's work per chunk is small and constant.
2. **Two taps.** `RecorderModel` reads the audio clock at each tap. `LoopEngine.cutLoop` asks the buffer for the stretch between them (shifted by the session's input latency) with 100 ms before it.
3. **Cutting.** `LoopCut` moves each tap to the note start nearest it: the level is the peak of each millisecond, a note start is where the next 15 ms rise most above the 15 ms before, and the cut goes 2 ms ahead of where the level first climbs a tenth of that rise. A tap with no clear note start within 60 ms stays where it is. The loop's last 10 ms then cross-fade into the audio just before its start, ending on the sample that preceded the first one, so the wrap continues the wave.
4. **Playing.** `LoopPlayer` schedules the loop as one buffer with the `.loops` option on an `AVAudioPlayerNode`. A test renders this offline and checks the output is the loop repeated sample for sample. `LoopPlayer.position` reads the node's sample time at the last render, wrapped at the loop's length; `LoopEngine` subtracts the session's output latency, so the playhead on the ring and the highlighted chord follow what is heard. `RingLayout` turns chord times into arcs and picks the chord under the playhead; both are tested. Only the ring's `Canvas` redraws every frame. It sets the sounding chord's index on `Playhead`, a small observable object, only when the index changes, and only the two views that read it redraw then: the chord row (`ChordRow`) and the button's VoiceOver value. The panel around them, with the key and tempo menus, does not, because rebuilding a menu while it is open loses the item being tapped.
5. **Features.** `Signal.loopFeatures` (off the main thread) downsamples the loop to about 12 kHz (the low-pass wrapping across the seam), tiles it three times so everything reads across the seam, and computes the chromagram (0.34 s Hann frames, a quarter-frame hop, notes C2 to B6 folded into 12 pitch classes) and the onset envelope (spectral flux, 512-sample frames every 128, detrended and scaled). FFTs and filtering use Accelerate.
6. **Theory.** `LoopAnalyzer`, an actor holding a `JSContext`, passes the features to `LoopCore.analyze` in `loopcore.js` as typed arrays and decodes the JSON it returns into `LoopAnalysis`: ranked tempo readings, beats and bars, chords, one key with its rival, Roman numerals, and display names. A chord's root is spelled as its Roman numeral in the key spells it, so borrowed and chromatic roots read as a musician writes them (Eb, Ab, Bb in C major; F# for ♯IV), and diatonic roots follow the key's sharps or flats; soundscape's chord timeline spells chords the same way. The bundle's entry point (`scripts/core-entry.ts`) also adds what the app shows but must not work out itself: soundscape's low-confidence flag for the key, the rival's name and a note on how it relates ("A minor (the relative minor, with the same notes)"), and soundscape's explanations with their teaching cards. When soundscape chooses the beat count itself it also ranks every reading of the loop's length (`tempoCandidates`); given a beat count it returns none. So `RecorderModel` keeps the readings from the first analysis, and choosing one from the tempo menu (or Half time, Double time) runs the theory again with that reading's beats and beats per bar, from the same features. `LoopAnalysis.keyIsAGuess` marks the key as a guess when the loop has fewer than 8 bars or the key has low confidence; the screen then greys it, says why, and shows the rival on a tap, with soundscape's sentence about the key.

**Corrections.** What the player sets (`Corrections`: a key, and chords by their time in the loop) is passed to the script as an analysis option. The bundle's entry point applies it after the detection with soundscape's own correction functions (`correctKey`, `correctChord`, then `reharmonize`, which counts the numerals from the corrected key and chords) and before it names chords and writes the explanations. The theory reruns from the kept features in milliseconds, so nothing is patched: a key the player set holds across Half time, Double time and the tempo menu because every run applies it. A key set by the player is marked `userSet`, loses its rival and is no longer shown as a guess. The 24 key names in the key menu come from the script too (`keyNames()`), so spelling stays in soundscape.

A chord fix is kept by the time in the middle of the chord it corrects, and applies to whichever chord span holds that time, so it survives a new tempo reading wherever a chord still sits there. A fix equal to its neighbour reads as one held chord: soundscape counts one numeral for the pair, and `LoopAnalysis.numeral(at:)` looks numerals up by the time they cover, so both chips show it. The chord picker's names come from the script (`chordNames(tonic, mode)`, every root with each of soundscape's eleven qualities, spelled by the same rule as the analysis, so a root reads the same in the picker and on the chord). Once the player has set two chords, soundscape's `suggestKey` may name a neighbour key they fit better (`keySuggestion`), which the panel offers.

**Teaching cards.** Each explanation names the chords it applies to by index. `LoopAnalysis.explanation(forChord:)` finds the one for a chord (the key's own explanation is left out), and a tap on a chip in the chord row opens a sheet with the chord's numeral in the key, the explanation and, when soundscape has one, its card: a title, a few paragraphs and an example progression shown as chips. soundscape writes explanations only for chords from outside the key (borrowed, secondary dominants, chromatic, modal), and a loop analysis finds no cadences, so a chord in the key gets one line ("F belongs to C major.") and its chip no dot. The card's example is shown, not played.

## Saved loops

See [ADR 0003](adr/0003-saved-loops.md). `LoopLibrary` owns a SwiftData `ModelContainer` with one model, `SavedLoop`, and a folder of audio files (`Application Support/Loops`). "Save" writes the playing loop with `LoopFile` (mono 32-bit float WAV at the loop's rate) and inserts a record holding the reading (beats, beats per bar), the corrections as JSON, and the key name, tempo and chord names for the list. `RecorderModel` keeps the record of the playing loop (`savedLoop`): every later analysis, from a correction or a new reading, writes its reading, corrections and summary back to it. Clearing the loop leaves the record.

Opening a saved loop clears whatever plays, reads the file, plays it, recomputes the features, and runs the theory twice: once letting soundscape choose the reading (so the tempo menu has its readings) and once with the saved reading, both with the saved corrections. Nothing of the analysis is stored. Every loop started or cleared moves a counter on, and features or a reading that finish after their loop was replaced are dropped, so they never show on the new loop or reach its saved record. Deleting a row removes its file and its record; a loop that is playing goes on, unsaved.

**Names.** A row's leading swipe or long press renames it, in an alert. `LoopName` (in `LoopCore`) cleans what was typed (white space collapsed, at most 60 characters; nothing left clears the name) and builds the list's heading (the name, else the key) and the share name (the name, else key, tempo and date, with "/" and ":" made "-"). The name is an optional `SavedLoop.name`, so stores written before it open through SwiftData's automatic lightweight migration. A named row keeps its key ahead of the chords. Renaming changes the share name, so the next share lays its files out again under it.

**Sharing** ([ADR 0004](adr/0004-sharing-a-loop.md)). The bundle's entry point adds `truth` to every analysis: the analysis, corrections applied, in the shape of soundscape's `GroundTruth` (built as soundscape builds GuitarSet's: Harte labels, numerals from `romanNumeral`, no-chord spans left out), with the loop's end added as its closing beat and bar line so soundscape's evaluation can cut the whole loop at its own length. `LoopLabels` decodes it, and `SavedLoop` keeps the latest copy with the rest of its summary. The share buttons are `ShareLink`s over two file URLs that `LoopLibrary.shareFiles` lays out in `tmp/Share/<id>/`: the WAV hard-linked under the loop's share name ("C major 120 BPM 2026-12-04.wav", made again only when the name changes) and the labels written beside it with that name as their `id`. The app sends nothing itself.

`LoopLibrary` remembers the files it laid out for each loop with the name and labels they came from, so the share buttons, which ask on every render, do no file work until one of those changes. Deleting a loop removes its shared copy too: the hard link would otherwise keep the audio on disk.

With `-inMemoryStore 1` the store is in memory and the files go to a scratch folder, so UI tests start empty.

## Interruptions and routes

The app has no background mode ([ADR 0002](adr/0002-audio-stops-in-the-background.md)): when the screen leaves, `RecorderModel.suspend()` stops the player and the engine; when it returns, the engine starts again. While the app is in front, two watchers started after the audio first comes up turn `AVAudioSession.interruptionNotification` (a call, another app's audio) and `AVAudioEngineConfigurationChange` (headphones in or out, another device) into the same two calls:

- `audioBroke()`: a recording in progress fails with "Recording was interrupted. Tap to start again." A playing loop stays in the looping state.
- `audioReturned()`: `LoopEngine.resume()` reactivates the session, installs a new microphone tap into a new `CaptureBuffer` (re-reading the input format and the latencies), starts the engine and plays the loop again from its start. While suspended it waits for the screen.

A media services reset (`AVAudioSession.mediaServicesWereResetNotification`: the system's audio server restarted) kills every audio object and the session's category. `RecorderModel.audioReset()` treats it as a break (`audioBroke()`), then `LoopEngine.rebuild()` makes a new `AVAudioEngine` and `LoopPlayer`, sets the session up again, listens and plays the loop from its start; the route watcher subscribes to the new engine. A reset while suspended is remembered and the rebuild waits for the screen. `mediaServicesWereLostNotification` is a plain break.

The session is `.playAndRecord` with `.measurement` mode and the options `.defaultToSpeaker` and `.allowBluetoothA2DP`: the loop can play on Bluetooth headphones while the phone's own microphone listens. The hands-free profile (`.allowBluetoothHFP`) is not allowed: it would take the headset's microphone, which is narrow-band telephone audio. A2DP output adds a large output latency, which the playhead already subtracts (`AVAudioSession.outputLatency`, read again after every break).

In debug builds `DebugHooks` turns the Darwin notification `app.loop.Loop.resetMediaServices` into a reset notification, so the UI tests (and `xcrun simctl spawn <device> notifyutil -p app.loop.Loop.resetMediaServices`) can produce one. The real audio objects survive this, so it tests the rebuild, not their loss.

A recording cannot survive a break because the capture buffer assumes gapless chunks on one clock, and a new route can bring a new sample rate.

## Shared analysis

The theory code is soundscape's `analyzeLoopFeatures` and what it calls, unchanged. It is measured there against labelled recordings, and this app gets those results by running the same code.

The signal features are implemented twice: in TypeScript in soundscape (which the measurements use) and in Swift here. `SignalParityTests` compare the two on a fixture loop: downsampled audio to 1e-6, chroma to 1e-5 of its peak, onsets to 1e-4. `LoopAnalyzerTests` check the end result equals soundscape's on the same loop. The reason for the split is speed; see [ADR 0001](adr/0001-native-signal-shared-theory.md).

## Timing

On an Apple M1 Pro, for a 16-second loop recorded at 48 kHz: features 25 ms, theory 10 ms (optimised build; 35 ms for features before they were downsampled once, not three copies). In the iOS Simulator a 6-second loop goes from second tap to chords on screen in about 130 ms (debug build). A phone has not been timed yet.

## Errors and logging

Failures go to the unified log through `Log` (subsystem `app.loop.Loop`; categories `audio`, `analysis` and `library`), with error descriptions public and file paths left out. To watch them:

```sh
log stream --predicate 'subsystem == "app.loop.Loop"' --level debug
```

Xcode's console shows them too, or `xcrun simctl spawn <device> log stream …` for the simulator. What the player can act on is also said on screen. Failures that end the current attempt use the failed state and its prompt (the microphone refused, the audio or the analysis script not starting, a loop too short, an interrupted recording). When start-up itself failed (the microphone refused, the audio or the analysis script not starting), nothing can record yet, so a tap in the failed state runs `prepare()` again rather than clearing to idle, and so does the screen coming back; the prompt changes only if the retry fails differently or succeeds. A refused microphone also shows an Open Settings button (`open-settings`). On iOS, changing the microphone permission in Settings ends the app, so the next launch starts afresh. Failures that leave the loop playing set `RecorderModel.notice`, shown in place of the prompt until the next tap: a save that failed, later changes to a saved loop that could not be written, a saved loop whose audio cannot be read. A failure to remove a file that is already gone is not logged.

## Demo input

Launched with `-demoInput 1`, the engine takes its audio from `DemoSource` (C, G, Am, F, a bar each at 120 BPM; with `-demoProgression borrowed`, C, F, Fm, C, whose F minor is borrowed from C minor and so has a teaching card) and never touches the microphone. The progression starts at the first tap and the second tap counts as landing on the nearest bar line. Cutting, playback and analysis are the real ones. With `-demoBars N` as well, the loop is exactly N bars whatever the time between the taps; the UI tests use it, because taps sent to the simulator land late by varying amounts. Each chord in the chord row is one accessibility element, `chord-0`, `chord-1` and so on, labelled with its name and numeral.

## Known limits

- Tap timing, input latency and the feel of the seam are untested on a phone; the simulator and the tests cover the logic, not the hardware.
- Interruptions, headphones and Bluetooth routes are handled in code but only the background path and a simulated media services reset are tested (in the simulator); calls, route changes, Bluetooth and a real reset need a phone.
- One loop, one layer. Recording over a playing loop would capture the loop from the speaker.
- Loops of bar counts other than 1, 2, 3, 4, 8 or 16 are read as the nearest fit. Twelve beats are read as 3 bars of 4 rather than 4 bars of 3: both give the same tempo, and only a weight against readings in 3 separates them, so four bars of a waltz show the wrong bar lines until the reading is changed in the tempo menu (if it is among the four shown).
