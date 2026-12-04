import AVFAudio
import LoopCore

/// The audio side of the app: listens to the microphone all the time it is on screen, cuts a
/// loop out of what it heard between two taps, and plays the loop back without a gap.
@MainActor
final class LoopEngine {
    enum Source {
        case microphone
        /// A built-in progression in place of the microphone (`-demoInput 1`).
        case demo
    }

    enum Failure: Error {
        case microphoneDenied
        case nothingRecorded
    }

    let source: Source
    /// With the demo input, the loop's length in bars when above 0 (`-demoBars 4`), so a test
    /// gets the same loop however late its taps land. 0 rounds the time between the taps.
    let demoBars: Int
    /// With the demo input, which progression plays (`-demoProgression borrowed`).
    let demoProgression: DemoSource.Progression
    private let engine = AVAudioEngine()
    private lazy var player = LoopPlayer(engine: engine)
    private var capture: CaptureBuffer?
    /// Seconds between a sound reaching the microphone and its samples being stamped.
    private var inputLatency = 0.0
    /// Seconds between the engine rendering a sample and it leaving the speaker.
    private var outputLatency = 0.0
    /// Length in seconds of the loop that is playing, 0 when none.
    private var loopLength = 0.0
    private var prepared = false

    init(source: Source, demoBars: Int = 0, demoProgression: DemoSource.Progression = .pop) {
        self.source = source
        self.demoBars = demoBars
        self.demoProgression = demoProgression
    }

    /// Seconds on the clock the audio hardware stamps its buffers with.
    func now() -> Double {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }

    /// Ask for the microphone, set the session up for music, and start listening.
    func prepare() async throws {
        guard !prepared else { return }
        let session = AVAudioSession.sharedInstance()
        switch source {
        case .demo:
            try session.setCategory(.playback)
            try session.setActive(true)
        case .microphone:
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.microphoneDenied }
            // Measurement mode turns off the gain control and voice processing that would
            // reshape the music.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
            inputLatency = session.inputLatency
            let format = engine.inputNode.outputFormat(forBus: 0)
            let capture = CaptureBuffer(sampleRate: format.sampleRate)
            self.capture = capture
            engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: capture))
        }
        outputLatency = session.outputLatency
        // The mixer must exist before the engine starts, or there is nothing to render.
        _ = engine.mainMixerNode
        try engine.start()
        prepared = true
    }

    /// The tap runs on an audio thread, so it is built outside the main actor.
    private nonisolated static func tap(into capture: CaptureBuffer) -> AVAudioNodeTapBlock {
        { buffer, when in
            guard let channel = buffer.floatChannelData?[0] else { return }
            capture.append(
                UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)),
                at: AVAudioTime.seconds(forHostTime: when.hostTime))
        }
    }

    /// The loop between two taps (times from `now()`), cut at the note starts nearest them.
    func cutLoop(from start: Double, to end: Double) throws -> Audio {
        let recording: (samples: [Float], offset: Double)?
        let sampleRate: Double
        switch source {
        case .microphone:
            sampleRate = capture?.sampleRate ?? 48_000
            recording = capture?.audio(from: start + inputLatency, to: end + inputLatency)
        case .demo:
            // The progression starts on the first tap; the second tap counts as landing on the
            // nearest bar line, as a player's would.
            sampleRate = 48_000
            let bars = demoBars > 0 ? Double(demoBars) : max(1, ((end - start) / DemoSource.bar).rounded())
            let lead = 0.1
            let silence = [Float](repeating: 0, count: Int(lead * sampleRate))
            let music = DemoSource.samples(
                seconds: bars * DemoSource.bar + 0.2, sampleRate: sampleRate, progression: demoProgression)
            recording = (silence + music, lead)
            return try cut(recording, sampleRate: sampleRate, length: bars * DemoSource.bar)
        }
        return try cut(recording, sampleRate: sampleRate, length: end - start)
    }

    private func cut(_ recording: (samples: [Float], offset: Double)?, sampleRate: Double, length: Double) throws -> Audio {
        guard let recording,
            let result = LoopCut().cut(
                recording.samples, sampleRate: sampleRate,
                from: recording.offset, to: recording.offset + length)
        else { throw Failure.nothingRecorded }
        return Audio(samples: result.samples, sampleRate: sampleRate)
    }

    func play(_ loop: Audio) {
        player.play(loop)
        loopLength = loop.duration
    }

    func stop() {
        player.stop()
        loopLength = 0
    }

    /// Seconds into the loop that is being heard now: the engine's render position, less the
    /// time the sound takes to reach the speaker. Nil when nothing plays.
    func position() -> Double? {
        guard loopLength > 0, let rendered = player.position else { return nil }
        let heard = (rendered - outputLatency).truncatingRemainder(dividingBy: loopLength)
        return heard < 0 ? heard + loopLength : heard
    }
}
