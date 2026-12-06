@AGENTS.md

# Session routine

1. If `dev/handoff.md` exists, read it first and check it against `git log` and `git status`.
2. Read `dev/plan.md`: the **Next** line says which step to do. Do steps in order.
3. Do one step. Run `./scripts/check.sh`. For anything visible, run only the UI tests the step adds or touches (`./scripts/ui-test.sh <id> testName ...`), then build, launch and drive the app in the iOS Simulator and confirm it yourself.
4. Update the matching doc in the same change. Commit with a Conventional Commits message.
5. Tick the step in `dev/plan.md`, move the **Next** line, and carry on with the next step.

# How much to test, and when

This is experimental work with no users, so a step is checked lightly and a phase thoroughly. A regression in an older feature may go unseen for a few steps; that is accepted, and the full run finds it.

- **Every step:** `check.sh` (the core tests and the build), the step's own UI tests, and one look in the simulator. A commit does not wait for the full UI suite.
- **The full UI suite** (`./scripts/ui-test.sh <id>`, about 14 minutes): at the end of a phase or after four or five steps, whichever comes first, and always before a pull request or a merge. Run it in the background and start the next step meanwhile. For work in one mode, the phase-end run can be that mode's half (`create` or `analyze`); both halves run before a pull request.
- **Sooner, the same step:** the full suite after a change to what both modes share: `RootView`, the audio session, `AudioBreaks`, `LoopLibrary`, or a model's suspend and resume.
- **A small phone** (an iPhone SE simulator, made and deleted for the purpose): only when a step adds to a row of controls or makes one wider.
- **Never loosened:** the core tests, the render budget test, and `SignalParityTests`.
- When a full run fails, find the commit with `git bisect` and the one failing test, fix it, and note in `dev/plan.md` when the full suite last passed and at which commit.

Manual checks (a real phone, a real room, an instrument, how it sounds) go in the plan's last section and are never the next step while other work is open.
