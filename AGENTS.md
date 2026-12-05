# Loop: agent rules

Native iOS looper that names the music theory of what you play: tap to start a loop, tap to close it, and it repeats while the app shows its chords, key and tempo. Companion to the soundscape web app. Swift 6, SwiftUI, AVAudioEngine, Accelerate, JavaScriptCore. No third-party dependencies.

## Structure

- `Loop/`: app target. Views, the recorder model and the audio session wiring. New files here are picked up automatically (file-system-synchronized group); do not edit `project.pbxproj` to add sources.
- `LoopCore/`: local Swift package. Everything that is not UI: signal features, the bridge to the analysis script, loop cutting, the capture buffer, gapless playback. Must not import SwiftUI or UIKit. Every public behaviour has a Swift Testing test, and it runs on the Mac with `swift test`.
- `LoopCore/Sources/Audition/`: a command-line tool in the package that writes the play mode's sounds as WAV files (`scripts/audition.sh`). The app does not link it.
- `LoopCore/Sources/LoopCore/Resources/loopcore.js`: generated from soundscape by `scripts/build-core.sh`. Never edit it by hand; change soundscape and rebuild.
- `LoopUITests/`: XCUITest target (synchronized folder, like `Loop/`). Tests drive the app with the demo input: launch arguments `-mode play` or `-mode listen` (the mode the app opens in; every Listen test passes `listen`, because the app remembers the last mode) `-demoInput 1` (built-in progression in place of the microphone) `-demoBars N` (the loop is exactly N bars, however late the taps land) `-demoProgression borrowed` (C F Fm C, which has a teaching card) `-inMemoryStore 1` (an empty in-memory store of saved loops, files in a scratch folder; every UI test uses it) and `-mutePlayback 1` (the loop plays at zero volume; every UI test uses it). Run with `scripts/ui-test.sh`; `check.sh` only builds them.
- `Config/Info.plist`: only keys Xcode cannot generate. It lives outside `Loop/` on purpose, so it is not copied as a resource.

## Rules

- `./scripts/check.sh` must pass before every commit.
- The music theory lives in soundscape (`src/core/loop.ts` and what it calls), where it is scored on labelled recordings. Do not re-implement theory in Swift. Swift owns only the signal features, and `SignalParityTests` hold them to soundscape's numbers: a change to frames, hops or scaling on either side needs `scripts/build-core.sh` rerun and the tests green.
- Swift 6 strict concurrency: no `@unchecked Sendable`, no `nonisolated(unsafe)` without a comment saying why. Closures the audio engine calls on its own threads are built in `nonisolated` functions.
- No dependency without an ADR in `docs/adr/`.
- Every view the simulator needs to find gets an `accessibilityIdentifier`.
- Audio leaves the device only when the person shares it. No network calls.
- Conventional Commits. Process notes (plans, handoffs, reviews) live in `dev/`, which is git-ignored. Committed files never link into it.

See `.claude/skills/loop-dev/SKILL.md` for how to build, run and verify.
