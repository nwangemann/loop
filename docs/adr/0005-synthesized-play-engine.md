# 5. Play mode: synthesized sound and an engine of our own

- Status: accepted
- Date: 2026-12-05

## Context

The play mode makes a loop from pads: drums and synths on a grid of steps, played live into a loop that is already going round. That needs sounds, something that fires them on time, and a way to change the loop while it plays without the audio stumbling. The project's standing rules bear on each: no third-party dependencies, Swift 6 strict concurrency with no unchecked escapes, and everything that is not UI in `LoopCore`, tested on the Mac.

## Options

- **Sounds.** Recorded samples (one-shot drums, multisampled instruments), or synthesis from parameters.
- **Sequencing.** `AVAudioUnitSampler` driven by `AVAudioSequencer`; an `AVAudioPlayerNode` per hit, scheduled ahead; or one `AVAudioSourceNode` whose render block is our own code.
- **Sharing state with the audio thread.** A lock-free queue built on unsafe pointers or atomics; or `Synchronization.Mutex`, taken on the audio thread only when it is free.

## Decision

- **Every sound is synthesized.** One drum voice (a pitched tone with a falling pitch, plus filtered noise) and one synth voice (band-limited oscillators through a filter that opens with each note, shaped by an envelope). A kit or a patch is a table of numbers. The app ships no audio files, so there is nothing to license or load, and a voice started from the same state gives the same samples, which tests compare exactly.
- **The engine is ours.** `PlayEngine` is a plain value type in `LoopCore` holding the sequencer and every voice, with no AVFoundation in it: `swift test` renders it into arrays and checks the samples. `PlayRenderer` wraps it for the audio thread and makes the one `AVAudioSourceNode` that plays it. The sampler and sequencer pair was rejected because it needs sound files, cannot be rendered offline in a test, and gives no path to our own synthesis; a player node per hit because it leaves voice management and timing to the app layer.
- **Steps sit on whole frames.** Each step's frame is worked out from the start of the loop, at 48 kHz, so rounding never accumulates and the loop is the same number of frames every pass.
- **The audio thread never waits, and nothing is unsafe.** `PlayRenderer` holds the engine, a queue of commands and a clock, each in a `Mutex`. The audio thread takes each only with `withLockIfAvailable`: if the main thread is in the middle of loading a whole pattern, that one buffer is silent; if it is adding a command, the commands wait one buffer; if the clock is being read, it is not updated that buffer. The main thread holds a lock for a few instructions at a time. Changes of structure (length, meter, layers, a synth's sound) are loaded whole; everything played live is a command.
- **Code on the audio thread allocates nothing.** Every array is sized when the engine is made or a pattern is loaded; there are no strings, closures, class instances or logging in the render path. A test holds the rendering speed with room to spare in an unoptimised build.

## Consequences

- The drums sound electronic, not acoustic. That suits a pattern maker; recorded kits or instruments would be a later decision with its own cost in bundle size (about 1 MB for one kit of one-shots, several for a multisampled instrument).
- A pattern is a small value (`PlayPattern`), so saving it is JSON ([ADR 0006](0006-saved-patterns.md)), an undo is a copy, and turning it into audio for Listen is a second offline engine run over it (`PlayBounce`).
- The play mode needs iOS 18 for `Synchronization`, which was already the app's minimum.
- A load during play can cost one silent buffer of a few milliseconds. It happens only on a change of structure, which the player has just asked for.
- How the sounds are judged by ear, and how the timing feels under a finger on a phone, cannot be settled by tests: the tests hold that hits fire on their frames and that a tap lands on the step nearest what was heard.
