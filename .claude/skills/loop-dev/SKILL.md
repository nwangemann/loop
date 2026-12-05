---
name: loop-dev
description: How to build, test, run and verify the Loop iOS app. Use before running checks, launching the app in the simulator, rebuilding the analysis script from soundscape, or adding files or targets to the Xcode project.
---

# Loop development

## Check

```sh
./scripts/check.sh
```

Runs `swift test` for `LoopCore` on the host, then an `xcodebuild build-for-testing` simulator build (app and UI tests) into `build/`. On failure it prints only the diagnostics; the full log is `build/check.log`.

Core only (fast loop): `swift test --package-path LoopCore`. Add `-c release` to see optimised timings; the timing test prints the split between signal features and theory.

## UI tests

```sh
./scripts/ui-test.sh 40729A3C-1835-4AAA-B6B1-38FC24F1FEF0
```

Runs every UI test in the given simulator (boots it itself; about 14 minutes for the 53 tests). Name what to run after the id to run less: `play` or `listen` for one mode's tests (about 7 minutes each), or test names (`./scripts/ui-test.sh <id> testTheStepEditorTurnsStepsOnAndOff`, under a minute). A step runs only its own tests; when the full suite runs is in `CLAUDE.md`, "How much to test, and when". Always pass this machine's id: with no argument the script picks a simulator by name ("iPhone 17", or `LOOP_SIMULATOR_NAME`), which may be one another session is using. On failure it prints the failing lines; the full log is `build/ui-test.log`. `check.sh` only compiles the UI tests, so run this after any change to a view.

Tap the loop button with `tapLoopButton()` (a coordinate tap at its centre), not `.tap()` on the element: with the ring inside the button, XCTest's own hit point for it misses, and the second tap of a recording is silently lost (the button stays on "Close loop").

Every test launches with `-mutePlayback 1` (set in `setUp`, so add arguments with `+=`), so the Mac stays quiet. Listen tests also pass `-mode listen` and Play tests `-mode play` (`PlayModeUITests`): the app remembers its last mode, and a launch argument overrides what it remembers (so a test of the remembering itself must launch without one). The mode switch is `app.segmentedControls["mode-picker"].buttons["Play"]`; Play's status line is `play-prompt`. Play's other identifiers: `pad-0` to `pad-7` (label is the drum's name, value "No hits", "1 hit", "2 hits"; a plain `.tap()` works on them) and `play-transport` (label Play, Stop or Resume; value "Beat 2 of 4, 3 hits" while playing, "3 hits" or "empty loop" stopped). The setup row: `tempo` (label "100 BPM"; opens a popover with `tempo-down`, `tempo-readout`, `tempo-up`, `tempo-slider`, `swing-slider`; the sliders are found as `app.sliders[...]`), the menus `bars` and `meter` (label is the current choice; items are `app.buttons["2 bars"]`, `app.buttons["3/4"]`), the meter's confirmation (`app.buttons["Clear and change"]`; it is a popover with no Cancel button, so a test says no by tapping outside it, on `play-prompt`) and `metronome` (value On or Off). Play's `tempo` shares its identifier with Listen's; only one is on screen. Layers: `layer-0` to `layer-3` (label "Drums" or the patch name; value "selected, 1 hit, muted"), `layer-add` (disabled until the scales have loaded from the script: wait for `isEnabled`, as the tests' `addLayer()` does). A tap on the selected layer, or `press(forDuration: 1)` on any, opens its settings: `app.switches["layer-mute"]` (tap it at `dx: 0.9`; the middle of the row is its label), `layer-volume`, and the sound as `app.buttons["Pad"]` in `layer-patch`. A synth layer shows `play-key` (a menu; label "C major"), `octave-down`, `octave-readout` ("Octave 2") and `octave-up`, and its pads are labelled "C2" to "C3". Tools above the pads: `record` (value On or Off), `erase` (not a button: find it with `element("erase")`; value On while armed or held; a test cannot hold it and tap a pad at once, so tests tap it, then a pad) and `undo` (disabled with nothing to undo). `repeat` (find it with `element("repeat")`; value "Off" or "On, 1/8"; a tap toggles it, `press(forDuration: 1)` opens its menu with `app.buttons["1/16"]`, `["1/8"]`, `["1/4"]` and, on a synth layer, the orders (`["Up and down"]`) and `["2 octaves"]`; choosing any setting turns it on; with it on, `pad(0).press(forDuration: 2)` writes several hits and one `undo` takes them all back). The step editor: `app.buttons["layer-steps"]` in a layer's settings opens it; steps are `element("step-<pad>-<step>")` (pad 0 is the bottom row, step counts from 0 through the whole loop; label "Kick, step 5", value "Off" or "On, velocity 100"; `.tap()` toggles, `press(forDuration: 0.2, thenDragTo:)` a step some rows up or down sets the velocity), `bar-previous`, `bar-readout` ("Bar 1 of 2"), `bar-next` (only with more than one bar), `steps-undo`, `steps-done`. The sheet cannot be swiped down. `play-key` shows the short form ("C", "Ebm") when the tools row is narrow, as on an iPhone SE; its accessibility label is always the full name. `octave-readout` shows only the number; its label is "Octave 2". Saving and the bridge: `pattern-menu` (value "Saved" or "Not saved") with items `app.buttons["Save"]`, `app.buttons["Patterns"]` and `app.buttons["Read it in Listen"]` (the tests' `pick(_:from:)` opens a menu and taps an item); in the Patterns sheet `patterns-list`, `pattern-row-N`, `pattern-title`, `rename-pattern-N` (after `swipeRight()` on the row; the alert is `app.alerts["Rename pattern"]`), `new-pattern`, `patterns-done`. With `-inMemoryStore 1` the pattern is not kept between launches; without it, it is (`Application Support/Loops/working-pattern.json`), so a hand run in the simulator starts with the last pattern. Two taps on one pad can land on the same step and count once, so tests tap different pads. In the simulator the pads are at y ≈ 680 (top row) and 775, x ≈ 61, 154, 247, 340; the transport is at (201, 354). A screenshot taken straight after `simctl launch` can show the home screen: take another. The tests launch with `-demoInput 1 -demoBars 4`: the demo progression, and a loop of exactly four bars however late the taps land. Add `-demoProgression borrowed` (through `recordDemoLoop(arguments:)`) for C F Fm C, whose Fm has a teaching card; the default progression has none. Find views by `accessibilityIdentifier` (`loop-button`, `tempo`, `key`, `chord-N`, `chord-sheet`, `explanation-title`, `card-title`, `key-note`, `key-use-rival`, `key-menu`, `key-reset`, `key-suggestion`, `chord-sheet-done`, `chord-note`, `root-N`, `quality-<name>` (`maj`, `min`, `7`; the rest under `quality-more`), `no-chord`, `chord-reset`, `half-time`, `double-time`, `save-loop`, `loops-button`, `loops-list`, `loop-row-N`, `loop-title`, `rename-loop-N`, `loops-done`, `share-loop`, `share-loop-N`, `open-settings`); the `element(_:)` helper searches every element type. Close the chord sheet with its Done button (`chord-sheet-done`). A swipe on `chord-sheet` only closes it when its content has not been scrolled: tapping a button low in the sheet scrolls it, and the swipe then scrolls back instead.

## Rebuild the analysis script

```sh
export PATH=~/.local/node/bin:$PATH && ./scripts/build-core.sh
```

Needs `../soundscape` (or `SOUNDSCAPE=<path>`) with its `node_modules`. It writes `loopcore.js` and the parity fixtures in `LoopCore/Tests/LoopCoreTests/Fixtures/`, then run the check: if the parity tests fail, the Swift signal code no longer matches soundscape's.

## Run in the simulator

1. Attach the simulator panel first (iPhone 17, id `40729A3C-1835-4AAA-B6B1-38FC24F1FEF0`; pass the id on every simulator call, other projects use other devices).
2. `./scripts/check.sh`, then install: `xcrun simctl install <id> build/Build/Products/Debug-iphonesimulator/Loop.app`.
3. Demo input, so nothing needs a microphone: `xcrun simctl spawn <id> defaults write app.loop.Loop demoInput -bool true` (once per install; `defaults delete` to go back to the microphone).
4. Launch, tap the big button (the ring, 300 points across) at (201, 356), wait, tap it again. The device is 402x874 points. With a loop playing the ring's centre moves to about (201, 339); Half time is near (77, 798) and Double time near (177, 798). Positions shift when the panel grows: read them from a screenshot when unsure.
5. Quit the app when done (`xcrun simctl terminate <id> app.loop.Loop`): a playing loop sounds on the Mac's speakers.

## Gotchas

- With demo input the progression (C, G, Am, F, a bar each, 120 BPM) starts on the first tap and the second tap counts as landing on the nearest bar line. Taps through the simulator tool are a second or more apart from when they are sent, so wait with `python3 -c "import time; time.sleep(n)"` between them and expect the bar count to vary by one.
- A loop of one or three bars is legitimate output, and the key shown for it is often not C major: short loops do not settle the key. That is the analysis's known limit, not an app bug.
- JavaScriptCore has no JIT inside an app or a command-line tool (the same on the Mac host as on a phone), so anything looped per sample in the script is about 40 times slower than in Node. That is why the signal features are Swift. Keep per-sample work out of `loopcore.js`.
- The mixer plays a mono loop at a fixed gain of about 0.707 (centre pan law); the gapless test accounts for it.
- A closure handed to `installTap` runs on an audio thread. Written inline in a `@MainActor` method it inherits the main actor and traps at run time; build it in a `nonisolated static` function, as `LoopEngine.tap(into:)` does.
- The project file is hand-written (`objectVersion = 77`), derived from Raindrop's. Sources under `Loop/` are synchronized automatically. Adding a target or a package means editing `project.pbxproj` by hand; keep the 24-character ids in the `A1…` series unique.
- `Info.plist` must stay in `Config/`. The microphone usage text is the build setting `INFOPLIST_KEY_NSMicrophoneUsageDescription` in `project.pbxproj` (both configurations).
- Never pass `booted` to `xcrun simctl`; use the device id.
- `build-core.sh` bundles with rolldown, which does not type-check. Type-check `scripts/core-entry.ts` against soundscape before rebuilding: write it with `@SOUNDSCAPE@` replaced to a scratch file, then from soundscape `npx tsc --ignoreConfig --noEmit --strict --exactOptionalPropertyTypes --noUncheckedIndexedAccess --allowImportingTsExtensions --module nodenext --moduleResolution nodenext --target es2023 --skipLibCheck --types node <file>`.
- `AVAudioFile.read(into:)` can stop short of the buffer's capacity (at a 4096-frame boundary): read in a loop until `framePosition == length`. And `close()` a file being written before reading it back.
- A `ShareLink` over a custom `Transferable` with conditional `FileRepresentation`s did not hand the share sheet files; `ShareLink` over file URLs does. The sheet's header still reads "Plain Text" for two files; Save to Files shows "2 Items". Saved files land in the simulator under `data/Containers/Shared/AppGroup/*/File Provider Storage/`.
- To check exported labels end to end: put the WAV and JSON in a folder with `{"pieces":[{"id":"loop","audio":"loop.wav","truth":"loop.json"}]}` as `index.json`, then from soundscape `npm run eval:loops -- --set <folder>`.
- soundscape spells flats with a plain "b" ("Eb major", "Ab"), not "♭".
- Do not make a view that holds a `Menu` depend on anything that changes while a loop plays (the sounding chord, the position). Rebuilding a menu while it is open drops the item being tapped: `testChoosingAnyKey` then fails every time, though a slow tap by hand may work. Per-chord state goes through `Playhead` and is read only by the views that draw it.
- A SwiftUI `.alert` does not pass `accessibilityIdentifier` to its text field or buttons: find them through the alert (`app.alerts["Rename loop"].textFields.firstMatch`, `.buttons["Rename"]`).
- To check a SwiftData schema change against real data: build the previous commit in a scratch `git worktree` with its own `-derivedDataPath`, install it, save a loop without `-inMemoryStore`, then install the new build over it and open Loops. `sqlite3` on the `.store` under the app's `Library/Application Support` shows the columns (`ZSAVEDLOOP`).
- Media services resets cannot happen in the simulator. Debug builds post one on the Darwin notification `app.loop.Loop.resetMediaServices`: from a UI test `notify_post(...)` (`import notify`), from the shell `xcrun simctl spawn <id> notifyutil -p app.loop.Loop.resetMediaServices`. The log then says "Audio engine rebuilt after a media services reset". In Swift the notify functions need `import notify`, not `Darwin`. Interruptions work the same way: `app.loop.Loop.interruptionBegan`, then `app.loop.Loop.interruptionEnded` (no `.shouldResume`: the app pauses) or `app.loop.Loop.interruptionEndedResume`. They fake only the notification; the session is not really interrupted.
- A custom `LabelStyle` (or other style) must not call a system style's `makeBody` directly: it reads the environment outside a view and SwiftUI logs "Accessing Environment<…>'s value outside of being installed on a View". Apply it instead: `Label(configuration).labelStyle(.iconOnly)`. `ui-test.sh` output shows these runtime issues as `warning:` lines in `build/ui-test.log`; there should be none.
- To find where a SwiftUI runtime issue comes from: `xcrun simctl launch --wait-for-debugger <id> app.loop.Loop <args>`, then `lldb` with `process attach --pid <pid>`, `breakpoint set -n _os_log_impl -c '(unsigned char)$x2 == 17'` (fault type) and a `bt` command on it; drive the app to the point it fires. `_os_log_fault_impl` does not catch them.
- The microphone path in the simulator: `testARefusedMicrophoneOffersSettings` launches with `-demoInput 0` after `resetAuthorizationStatus(for: .microphone)` and refuses the alert through Springboard. With the microphone allowed, the app may abort at start with CoreAudio's "Initialize: RPC timeout. Apparently deadlocked" while macOS asks whether Simulator may use the Mac's microphone; that is the host, not the app. `simctl privacy … grant microphone` ends a running app, as Settings does on a phone.
- App logs: `xcrun simctl spawn <id> log stream --style compact --predicate 'subsystem == "app.loop.Loop"' --level debug`.

## Play engine: code that runs on the audio thread

`PlayEngine.apply`, `PlayEngine.render`, the voices' `render` and `PlayRenderer.render` run on the audio thread. In them:

- Allocate nothing: every array is sized in `init` or `load` and never grows; no `String`, no new closures that capture, no class instances, no `any`, no `Dictionary`, no logging, no `print`.
- Never wait: `PlayRenderer` uses only `withLockIfAvailable` on that thread.
- A voice starts every note from the same state (phases at zero, noise reseeded), so renders are repeatable and tests compare samples exactly.
- Write inner loops as `while` over raw pointers (`baseAddress`), and read a struct's fields into locals before the loop. The app's debug builds are unoptimised: a `for` over a range, an array subscript, or a field read through a struct that holds a `String` or an array (it is copied whole each time) costs many times more there. This took the budget test from 5.4 s to 0.8 s.
- Mix and clear with Accelerate (`vDSP_vclr`, `vDSP_vsma`), which is fast in any build.
- After changing a voice or the mixer, read the line the budget test prints (`swift test --package-path LoopCore --filter RenderWithRoomToSpare`): 10 s of four busy drum layers took about 0.8 s unoptimised and 0.13 s optimised (`-c release`) on an M1 Pro. Drums with eighteen synth voices: 0.5 s and 0.10 s. Its limits are 3 s and 1 s.
- A layer with its repeat on does not sound a `noteOn`; the note sounds when the next step on the rate fires, so nothing is heard while the loop is stopped. In engine tests read what a repeat played with `engine.takeGenerated()` rather than by counting onsets of long sounds.
- `PlayPattern()` defaults to 100 BPM. Tests that expect 6000 frames a step must pass `tempo: 120`.
- A sine, a smoothed saw and a click all start from zero, so their first non-zero sample is one frame after their step's frame. A two-oscillator patch beats; test tuning with a one-oscillator patch (Keys).
