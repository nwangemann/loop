@AGENTS.md

# Session routine

1. If `dev/handoff.md` exists, read it first and check it against `git log` and `git status`.
2. Read `dev/plan.md`: the **Next** line says which step to do. Do steps in order.
3. Do one step. Run `./scripts/check.sh`. For anything visible, build, launch and drive the app in the iOS Simulator and confirm it yourself.
4. Update the matching doc in the same change. Commit with a Conventional Commits message.
5. Tick the step in `dev/plan.md`, move the **Next** line, and carry on with the next step.

Manual checks (a real phone, a real room, an instrument, how it sounds) go in the plan's last section and are never the next step while other work is open.
