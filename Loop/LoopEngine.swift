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
    /// Play at zero volume (`-mutePlayback 1`), so UI tests run silently. The engine still renders,
    /// so the playhead moves as it would aloud.
    let mutesPlayback: Bool
    /// Replaced, with the player, after a media services reset: the old ones no longer work.
    private var engine = AVAudioEngine()
    private lazy var player = LoopPlayer(engine: engine)
    private var capture: CaptureBuffer?
    /// Seconds between a sound reaching the microphone and its samples being stamped.
    private var inputLatency = 0.0
    /// Seconds between the engine rendering a sample and it leaving the speaker.
    private var outputLatency = 0.0
    /// Length in seconds of the loop that is playing, 0 when none.
    private var loopLength = 0.0
    /// The loop that is playing, to start again after a break.
    private var current: Audio?
    private var prepared = false

    init(
        source: Source, demoBars: Int = 0, demoProgression: DemoSource.Progression = .pop, mutesPlayback: Bool = false
    ) {
        self.source = source
        self.mutesPlayback = mutesPlayback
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
        if source == .microphone {
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.microphoneDenied }
        }
        try start()
        prepared = true
    }

    /// Set the session up, listen if the source is the microphone, and start the engine.
    private func start() throws {
        let session = AVAudioSession.sharedInstance()
        try configure(session)
        if source == .microphone { listen() }
        outputLatency = session.outputLatency
        // The mixer must exist before the engine starts, or there is nothing to render.
        engine.mainMixerNode.outputVolume = mutesPlayback ? 0 : 1
        try engine.start()
    }

    /// Give the session this mode's category and make it active. Done on every start and
    /// resume, not once: the play mode sets its own category while it has the screen.
    private func configure(_ session: AVAudioSession) throws {
        switch source {
        case .demo:
            try session.setCategory(.playback)
        case .microphone:
            // Measurement mode turns off the gain control and voice processing that would
            // reshape the music. A2DP lets the loop play on Bluetooth headphones while the
            // microphone stays the phone's own; the hands-free profile, which would take the
            // headset's microphone, is left out because it is telephone quality.
            try session.setCategory(
                .playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        }
        try session.setActive(true)
    }

    /// After a media services reset every audio object is dead and the session has lost its
    /// category: build a new engine and player, set the session up again, and play the loop
    /// from its start. Watchers of `configurationChanges()` must subscribe again.
    func rebuild() throws {
        guard prepared else { return }
        engine = AVAudioEngine()
        player = LoopPlayer(engine: engine)
        try start()
        if let current { player.play(current) }
    }

    /// Install the microphone tap into a new capture buffer. Called again after every break: the
    /// buffer assumes each chunk follows the last without a gap, and a new route can bring a new
    /// sample rate.
    private func listen() {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        inputLatency = AVAudioSession.sharedInstance().inputLatency
        let format = input.outputFormat(forBus: 0)
        let capture = CaptureBuffer(sampleRate: format.sampleRate)
        self.capture = capture
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: capture))
    }

    /// Stop all audio, for the background: the app has no background mode, so it neither plays
    /// nor listens out of sight.
    func suspend() {
        guard prepared else { return }
        player.node.stop()
        engine.stop()
    }

    /// Start again after a break (an interruption, a route change, the background): listen anew
    /// and play the loop from its start.
    func resume() throws {
        guard prepared else { return }
        let session = AVAudioSession.sharedInstance()
        try configure(session)
        if source == .microphone { listen() }
        outputLatency = session.outputLatency
        try engine.start()
        if let current { player.play(current) }
    }

    /// Each time this engine's input or output changes (headphones in or out, another device).
    /// The engine has stopped by the time one arrives. Tied to the current engine, so subscribe
    /// again after `rebuild()`.
    func configurationChanges() -> some AsyncSequence<Void, Never> {
        AudioBreaks.routeChanges(of: engine)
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
        current = loop
    }

    func stop() {
        player.stop()
        loopLength = 0
        current = nil
    }

    /// Seconds into the loop that is being heard now: the engine's render position, less the
    /// time the sound takes to reach the speaker. Nil when nothing plays.
    func position() -> Double? {
        guard loopLength > 0, let rendered = player.position else { return nil }
        let heard = (rendered - outputLatency).truncatingRemainder(dividingBy: loopLength)
        return heard < 0 ? heard + loopLength : heard
    }
}
