# 1. Signal features in Swift, theory in soundscape's code under JavaScriptCore

- Status: accepted
- Date: 2026-12-03

## Context

soundscape already analyses music: about 4,400 lines of TypeScript with no browser dependencies, scored against labelled recordings, with a loop mode (`analyzeLoop`) added for this app. Loop needs the same analysis on a phone, within about a second of the loop closing, without a server.

The first plan was to bundle that TypeScript and run all of it in JavaScriptCore. Measured on an Apple M1 Pro, a 16-second loop recorded at 48 kHz took about 13 seconds. JavaScriptCore has no JIT inside an app (or a command-line tool), and the interpreter runs the per-sample loops roughly 40 times slower than Node. Stage by stage, for the loop tiled three times:

| Stage                           | Time    |
| ------------------------------- | ------- |
| Downsampling                    | 4.1 s   |
| Chromagram                      | 2.7 s   |
| Onset envelope                  | 2.2 s   |
| Tempo readings                  | 4 ms    |
| Chords (and the rest of theory) | ~4 ms   |

Three small signal routines take all the time. Everything that is music theory takes milliseconds.

## Options

- **All in JavaScriptCore.** Fails the time budget by an order of magnitude.
- **A hidden `WKWebView`.** Web views have a JIT. It would work, at the cost of a web view to manage, asynchronous message passing and copying audio through it.
- **Port everything to Swift.** Fast, but two copies of the theory, and the Swift copy would have no evaluation behind it.
- **Split at the features.** Swift computes the chromagram and onset envelope; the bundled TypeScript does the rest.

## Decision

Split at the features. soundscape's loop analysis is in two halves for this purpose: `loopFeatures` (signal) and `analyzeLoopFeatures` (theory). `LoopCore.Signal` re-implements the first with Accelerate, using the same frame sizes, hops, windows and scaling. `scripts/build-core.sh` bundles the second into `loopcore.js`, which `LoopAnalyzer` runs in a `JSContext`.

Parity is tested, not assumed: `build-core.sh` also writes what soundscape computes for a fixture loop, and the Swift tests compare downsampled audio, chroma frames, onset values and the final analysis against it.

## Consequences

- A 16-second loop is analysed in about 45 ms in an optimised build on the same machine (36 ms features, 9 ms theory): roughly 300 times faster, and well inside the budget. A phone has not been timed yet.
- The theory stays in one place, with its measurements. An improvement to chords, key or tempo in soundscape reaches the app by rebuilding the script.
- The signal features exist twice. A change to them in soundscape must be mirrored in Swift; the parity tests fail until it is.
- `loopcore.js` is generated and checked in, so the app builds without Node. Its first line names the soundscape revision it came from.
- The script must stay free of per-sample work. Anything heavy added to the theory half would bring the slowness back.
