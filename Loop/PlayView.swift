import LoopCore
import SwiftUI

/// The play mode's screen: a loop made by playing pads. The ring shows the loop going round
/// with its hits on it, its centre starts and stops it, and the pads below play into it.
struct PlayView: View {
    let model: PlayModel
    /// Hand the pattern to Listen as a loop.
    var readInListen: () -> Void = {}
    @Environment(\.scenePhase) private var scenePhase
    @State private var lights = PadLights()

    var body: some View {
        VStack(spacing: 0) {
            PlaySetup(model: model, readInListen: readInListen)
            LayerStrip(model: model)
                .padding(.top, 8)
            Spacer(minLength: 12)
            ring
            Text(prompt)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .padding(.top, 12)
                .accessibilityIdentifier("play-prompt")
            Spacer(minLength: 12)
            PadTools(model: model)
                .padding(.bottom, 10)
            PadGrid(model: model, lights: lights)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color("Background").ignoresSafeArea())
        .task { model.prepare() }
    }

    private var ring: some View {
        ZStack {
            // Only the ring redraws every frame, and only while the loop is going round and in
            // view; 60 frames a second is smooth for a ring that turns once a loop.
            if model.isPlaying, model.isRunning {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase != .active)) { _ in
                    let heard = model.heardFrame()
                    PlayRing(pattern: model.pattern, heardFrame: heard)
                        .onChange(of: lit(at: heard), initial: true) { _, mask in lights.lit = mask }
                        .onChange(of: beat(at: heard), initial: true) { _, beat in lights.beat = beat }
                }
            } else {
                PlayRing(pattern: model.pattern, heardFrame: nil)
                    .onAppear {
                        lights.lit = 0
                        lights.beat = nil
                    }
            }
            Button(action: model.toggleTransport) {
                Image(systemName: model.isPlaying && !model.isPaused ? "stop.fill" : "play.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 72, height: 72)
                    .background(Color.primary.opacity(0.1), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact, trigger: model.isPlaying)
            .accessibilityIdentifier("play-transport")
            .accessibilityLabel(model.isPaused ? "Resume" : model.isPlaying ? "Stop" : "Play")
            .accessibilityValue(transportValue)
        }
        .frame(width: PlayRing.size, height: PlayRing.size)
    }

    /// The pads of the selected layer that the loop is sounding now, as a bit for each.
    private func lit(at heardFrame: Double?) -> UInt8 {
        guard let heardFrame else { return 0 }
        let notes = model.padNotes
        return model.pattern
            .hitsSounding(track: model.selectedTrack, heardFrame: heardFrame, window: PlayRing.litFrames)
            .reduce(0) { mask, hit in
                guard let pad = notes.firstIndex(of: hit.note), pad < 8 else { return mask }
                return mask | (1 << UInt8(pad))
            }
    }

    /// The beat being heard, counted from 0.
    private func beat(at heardFrame: Double?) -> Int? {
        guard let heardFrame else { return nil }
        let timing = model.pattern.timing
        return Int(heardFrame / (timing.framesPerStep * Double(model.pattern.meter.stepsPerBeat)))
    }

    /// For VoiceOver and the UI tests: where the loop is and how much is in it.
    private var transportValue: String {
        let hits = total == 0 ? "empty loop" : total == 1 ? "1 hit" : "\(total) hits"
        guard let beat = lights.beat else { return hits }
        let beats = model.pattern.bars * model.pattern.meter.beatsPerBar
        return "Beat \(beat + 1) of \(beats), \(hits)"
    }

    private var total: Int { model.pattern.tracks.reduce(0) { $0 + $1.hitCount } }

    private var prompt: String {
        if let failure = model.failure { return failure }
        if let notice = model.notice { return notice }
        if model.isPaused { return "Paused. Tap to resume" }
        guard model.isRunning else { return "Starting the audio" }
        if model.isErasing { return "Tap a pad to erase it, or Erase again to empty the layer" }
        if !model.isRecording { return "Record is off. The pads sound and nothing is kept" }
        if model.isPlaying { return "Playing. Tap the pads to add to the loop" }
        return total == 0 ? "Tap a pad to start a loop" : "Stopped. Tap a pad or play to go on"
    }
}
