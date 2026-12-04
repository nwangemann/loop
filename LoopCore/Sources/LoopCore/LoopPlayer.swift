import AVFAudio

/// Plays a loop without a gap at the seam: one buffer scheduled to repeat, which the audio
/// engine joins sample to sample.
public final class LoopPlayer {
    public let node = AVAudioPlayerNode()
    private let engine: AVAudioEngine
    private var attached = false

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
    }

    public func stop() {
        node.stop()
    }

    /// Seconds into the loop that is sounding now, or nil when nothing plays.
    public func position(loopLength: Double) -> Double? {
        guard node.isPlaying, loopLength > 0, let render = node.lastRenderTime,
            let played = node.playerTime(forNodeTime: render)
        else { return nil }
        let seconds = Double(played.sampleTime) / played.sampleRate
        return seconds.truncatingRemainder(dividingBy: loopLength)
    }
}
