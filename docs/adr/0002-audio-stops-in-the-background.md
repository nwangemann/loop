# 2. Audio stops in the background

- Status: accepted
- Date: 2026-12-03

## Context

Loop listens to the microphone the whole time it is open, so the audio before the first tap is already recorded when the player taps. A playing loop also sounds through the speaker. iOS lets an app keep both running out of sight if it declares the `audio` background mode.

Audio also breaks while the app is in front: a phone call or another app's audio interrupts the session, and plugging in or pulling out headphones changes the route, which stops the engine. A route change can also change the input's sample rate.

## Options

- **The `audio` background mode.** The loop keeps sounding with the app out of sight, as a music player's would. The microphone stays open too, because the app always listens; iOS shows the recording indicator, and the app keeps recording a room nobody is looking at.
- **No background mode.** Everything stops when the app leaves the screen, and comes back when it returns.

## Decision

No background mode. On leaving the screen the engine stops; on return it starts again, and a loop that was playing plays again from its start. Interruptions and route changes are handled the same way while the app is in front: the engine restarts when the break ends.

A recording in progress is thrown away by any break, with a message. The capture buffer assumes each chunk of audio follows the last without a gap and takes its clock from the first chunk, so a recording that spans a break would be cut from the wrong audio. After every break the app makes a new capture buffer and installs the microphone tap again, reading the input format afresh.

## Consequences

- An app that listens to a room never does so unseen.
- A loop cannot be kept playing as a backing track while another app is in front. If that is wanted later, it needs the background mode and a way to stop listening while keeping the loop, which is a separate decision.
- Calls, headphones and Bluetooth cannot be produced in the simulator; the background path is covered by UI tests, the others by checks on a phone.
