import AVFAudio

/// Plays a loop without a gap at the seam: one buffer scheduled to repeat, which the audio
/// engine joins sample to sample.
public final class LoopPlayer {
    public let node = AVAudioPlayerNode()
    private let engine: AVAudioEngine
    private var attached = false
    /// Frames in the loop that is playing, 0 when none.
    private var frames = 0
    private var sampleRate = 0.0

    /// The engine is the caller's: it starts and stops it, and may use it for input as well.
    public init(engine: AVAudioEngine) {
        self.engine = engine
    }

    /// Start looping `loop`, replacing whatever was playing. The engine must be running.
    public func play(_ loop: Audio) {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: loop.sampleRate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(loop.samples.count)),
            !loop.samples.isEmpty
        else { return }
        buffer.frameLength = buffer.frameCapacity
        loop.samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData![0].update(from: source.baseAddress!, count: source.count)
        }
        if attached { engine.disconnectNodeOutput(node) } else { engine.attach(node) }
        attached = true
        engine.connect(node, to: engine.mainMixerNode, format: format)
        node.stop()
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        node.play()
        frames = loop.samples.count
        sampleRate = loop.sampleRate
    }

    public func stop() {
        node.stop()
        frames = 0
    }

    /// Seconds into the loop at the last render, on the audio engine's own sample clock, or nil
    /// when nothing plays or nothing has been rendered yet.
    public var position: Double? {
        // `playerTime(forNodeTime:)` raises an Objective-C exception for a render time without a
        // valid sample time (after `play`, before the first render), so check it first.
        guard node.isPlaying, frames > 0, let render = node.lastRenderTime, render.isSampleTimeValid,
            let played = node.playerTime(forNodeTime: render), played.sampleTime >= 0
        else { return nil }
        return Double(Int(played.sampleTime) % frames) / sampleRate
    }
}
