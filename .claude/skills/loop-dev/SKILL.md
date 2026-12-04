---
name: loop-dev
description: How to build, test, run and verify the Loop iOS app. Use before running checks, launching the app in the simulator, rebuilding the analysis script from soundscape, or adding files or targets to the Xcode project.
---

# Loop development

## Check

```sh
./scripts/check.sh
```

Runs `swift test` for `LoopCore` on the host, then an `xcodebuild` simulator build into `build/`. On failure it prints only the diagnostics; the full log is `build/check.log`.

Core only (fast loop): `swift test --package-path LoopCore`. Add `-c release` to see optimised timings; the timing test prints the split between signal features and theory.

## Rebuild the analysis script

```sh
export PATH=~/.local/node/bin:$PATH && ./scripts/build-core.sh
```

Needs `../soundscape` (or `SOUNDSCAPE=<path>`) with its `node_modules`. It writes `loopcore.js` and the parity fixtures in `LoopCore/Tests/LoopCoreTests/Fixtures/`, then run the check: if the parity tests fail, the Swift signal code no longer matches soundscape's.

## Run in the simulator

1. Attach the simulator panel first (iPhone 17, id `40729A3C-1835-4AAA-B6B1-38FC24F1FEF0`; pass the id on every simulator call, other projects use other devices).
2. `./scripts/check.sh`, then install: `xcrun simctl install <id> build/Build/Products/Debug-iphonesimulator/Loop.app`.
3. Demo input, so nothing needs a microphone: `xcrun simctl spawn <id> defaults write app.loop.Loop demoInput -bool true` (once per install; `defaults delete` to go back to the microphone).
4. Launch, tap the big button at (201, 357), wait, tap it again. The device is 402x874 points. With a loop playing the button's centre moves to about (201, 340); Half time is near (77, 784) and Double time near (174, 784).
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
