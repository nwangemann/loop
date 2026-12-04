# How it was built

Loop was built with an AI coding agent (Claude Code) working in the repository under the rules in `AGENTS.md`, with a person setting direction and making the product decisions.

The order of work was chosen to find out early whether the idea held:

1. **Measure before building.** Before any app code, the loop analysis was added to soundscape and scored on loops cut from labelled recordings, clean and degraded to stand in for a phone microphone, against bars set in advance. Chords and tempo passed; key on short loops did not, and the app presents it accordingly.
2. **Test the risky assumption.** The plan to run the analysis as JavaScript on the phone was timed before anything depended on it. It was far too slow, the profile showed why, and the design changed to native signal code with parity tests.
3. **Then the app.** Loop cutting, the seam, capture and playback were written as a package with tests that run on a Mac, including an offline render that checks playback is gapless. The screen came last and was driven in the iOS Simulator with a built-in demo input.

Rules the agent works under: every change passes `scripts/check.sh`; logic lives in the tested package, views stay thin; decisions with alternatives get an ADR; documentation changes in the same commit as the code; and what only a person with a phone and an instrument can judge is listed as such, not claimed.
