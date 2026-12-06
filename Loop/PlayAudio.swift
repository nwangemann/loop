import AVFAudio
import LoopCore

/// The audio side of the play mode: an engine with a node that plays a `PlayRenderer`, and a
/// reverb unit after it. It
/// takes no input, so the session is playback only and the microphone is never asked for.
@MainActor
final class PlayAudio {
    private let renderer: PlayRenderer
    /// Play at zero volume (`-mutePlayback 1`); the engine still renders, so the loop moves.
    private let mutesPlayback: Bool
    /// Replaced after a media services reset: the old one no longer works.
    private var engine = AVAudioEngine()
    /// The pattern's reverb, and the unit of the current engine that makes it.
    private var reverbAmount: Float
    private var reverb: AVAudioUnitReverb?
    private var started = false
    /// Seconds between the engine rendering a sample and it leaving the speaker.
    private(set) var outputLatency = 0.0

    init(renderer: PlayRenderer, mutesPlayback: Bool = false, reverb: Float = 0) {
        self.renderer = renderer
        self.mutesPlayback = mutesPlayback
        reverbAmount = reverb
    }

    /// How much reverb, 0 to 1. Kept through a rebuild; with none the unit is stepped round.
    func setReverb(_ amount: Float) {
        guard amount != reverbAmount else { return }
        reverbAmount = amount
        if let reverb { PlayReverb.set(reverb, amount: amount) }
    }

    /// The engine is rendering.
    var isRunning: Bool { engine.isRunning }

    /// Seconds on the clock the audio hardware stamps its buffers with.
    func now() -> Double {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }

    /// Set the session up and start rendering. Safe to call again.
    func start() throws {
        guard !started else { return try resume() }
        try build()
        started = true
    }

    /// Stop rendering: the background, another mode on screen, or a pause.
    func suspend() {
        guard started else { return }
        engine.stop()
    }

    /// Start again after a break. The pattern and the place in it live in the renderer, so
    /// they are as they were.
    func resume() throws {
        guard started else { return }
        try configureSession()
        try engine.start()
    }

    /// After a media services reset: a new engine and node around the same renderer. Watchers
    /// of `routeChanges()` must subscribe again.
    func rebuild() throws {
        guard started else { return }
        engine = AVAudioEngine()
        try build()
    }

    /// Each time this engine's output changes (headphones in or out, another device). Tied to
    /// the current engine.
    func routeChanges() -> some AsyncSequence<Void, Never> {
        AudioBreaks.routeChanges(of: engine)
    }

    private func build() throws {
        try configureSession()
        let node = renderer.sourceNode()
        let reverb = PlayReverb.unit(amount: reverbAmount)
        self.reverb = reverb
        engine.attach(node)
        engine.attach(reverb)
        engine.connect(node, to: reverb, format: PlayRenderer.format)
        engine.connect(reverb, to: engine.mainMixerNode, format: PlayRenderer.format)
        engine.mainMixerNode.outputVolume = mutesPlayback ? 0 : 1
        try engine.start()
    }

    /// Playback only, with a short buffer so a touch is heard quickly. Set on every start and
    /// resume: the listen mode sets its own category while it has the screen.
    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback)
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        outputLatency = session.outputLatency
    }
}
