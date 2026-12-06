# How it was built

Loop, a loop-based sandbox for exploring music theory through audio analysis (Analyze) and synthesized patterns (Create), was built with an AI coding agent (Claude Code) working in the repository under the rules in `AGENTS.md`, with a person setting direction and making the product decisions.

The order of work was chosen to find out early whether the idea held:

1. **Measure before building.** Before any app code, the loop analysis was added to soundscape and scored on loops cut from labelled recordings, clean and degraded to stand in for a phone microphone, against bars set in advance. Chords and tempo passed; key on short loops did not, and the app presents it accordingly.
2. **Test the risky assumption.** The plan to run the analysis as JavaScript on the phone was timed before anything depended on it. It was far too slow, the profile showed why, and the design changed to native signal code with parity tests.
3. **Then the app.** Loop cutting, the seam, capture and playback were written as a package with tests that run on a Mac, including an offline render that checks playback is gapless. The screen came last and was driven in the iOS Simulator with a built-in demo input.

After the first build, features grew in small steps, each one proving itself:

- **UI tests first.** Each step that changes the screen comes with an XCUITest that drives the app in the simulator with the demo input: a fixed progression, a loop of an exact number of bars, an empty in-memory store and silent playback, so a run is repeatable and needs no microphone. The agent also launches the app and looks at the result itself before calling a step done. A step runs only its own UI tests; the whole suite, which takes many minutes, runs at the end of a phase and before a pull request, since nobody is using the app yet and a late-found regression is cheap to trace through small commits.
- **One source of music theory.** When the player corrects a chord or a key, the app does not work out the consequences itself. The corrections go back into soundscape's analysis, which applies them with the same functions it is scored with, so numerals, explanations and key suggestions follow without a second implementation in Swift.
- **Audits ranked by impact.** At intervals the agent reviewed the whole project (bugs, performance, foundations, documentation) and ranked what it found by impact and cost. The fixes went in one small commit each, in that order: start-up failures and their retry first, drawing work on the ring next, then continuous integration and moving the analysis reruns into the tested package, where a stand-in for the theory lets tests control exactly when each run finishes.
- **The hard part first.** Create mode began as a written proposal: whether it was worth building, the decisions it turned on, and the steps in order. The riskiest question (can an engine of our own run on the audio thread under strict concurrency, with no unsafe code, fast enough) was built and measured before any screen. Each later step was small: a piece of the package with its tests, or a piece of the screen with its UI tests and a look in the simulator, including on the smallest phone.
- **Honest limits.** Anything only a phone, a room or an instrument can settle (latency, the seam's click, how loud the loop is, Bluetooth timing) stays on a list of manual checks rather than being claimed from the simulator.

Rules the agent works under: every change passes `scripts/check.sh`; logic lives in the tested package, views stay thin; decisions with alternatives get an ADR; documentation changes in the same commit as the code; and what only a person with a phone and an instrument can judge is listed as such, not claimed.
