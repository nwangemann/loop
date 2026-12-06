import AVFAudio

/// A play pattern as audio: one pass of the loop, ready to save, share or analyse.
public enum PlayBounce {
    /// One loop of `pattern` in mono at the engine's rate, exactly `timing.loopFrames` long.
    ///
    /// The loop is played `passes` times and the last is kept, so a sound that rings past the
    /// loop's end is there at its start, and the audio repeats without a gap, as the pattern
    /// does when it plays. The metronome is left out; muted layers are silent. An echo's tail
    /// takes longer to settle, so a pattern with one is given a third pass unless told otherwise.
    ///
    /// A pattern with reverb is played through the same reverb unit the app plays through, by
    /// an audio engine rendering offline; without, the samples are the play engine's own.
    ///
    /// `backing` is the audio of the pattern's backing loop, which the pattern only names; with
    /// it the bounce is the pattern over the loop, as it is heard, and without it the pattern alone.
    public static func render(_ pattern: PlayPattern, passes: Int? = nil, backing: [Float] = []) -> Audio {
        let passes = max(1, passes ?? (pattern.hasEcho ? 3 : 2))
        if pattern.fx.reverb > 0,
            let audio = try? throughReverb(pattern, passes: passes, amount: pattern.fx.reverb, backing: backing)
        {
            return audio
        }
        return dry(pattern, passes: passes, backing: backing)
    }

    static func dry(_ pattern: PlayPattern, passes: Int, backing: [Float] = []) -> Audio {
        var engine = PlayEngine(pattern: pattern)
        if pattern.backing != nil { engine.setBacking(backing) }
        engine.apply(.setPlaying(true))
        let frames = engine.timing.loopFrames
        let chunk = 4096
        var left = [Float](repeating: 0, count: chunk)
        var right = [Float](repeating: 0, count: chunk)
        var samples = [Float](repeating: 0, count: frames)
        for pass in 0..<max(1, passes) {
            let keep = pass == max(1, passes) - 1
            var done = 0
            while done < frames {
                let count = min(chunk, frames - done)
                left.withUnsafeMutableBufferPointer { left in
                    right.withUnsafeMutableBufferPointer { right in
                        engine.render(
                            left: UnsafeMutableBufferPointer(rebasing: left[0..<count]),
                            right: UnsafeMutableBufferPointer(rebasing: right[0..<count]))
                    }
                }
                if keep {
                    for index in 0..<count { samples[done + index] = 0.5 * (left[index] + right[index]) }
                }
                done += count
            }
        }
        return Audio(samples: samples, sampleRate: engine.sampleRate)
    }

    enum BounceError: Error {
        case noBuffer
        case stopped
    }

    /// The pattern through its node and a reverb unit, straight to the output (a mixer would
    /// change the level), rendered as fast as it goes. The reverb's own tail wraps as the
    /// pattern's does, since the last pass hears the pass before it.
    static func throughReverb(_ pattern: PlayPattern, passes: Int, amount: Float, backing: [Float] = []) throws -> Audio {
        let renderer = PlayRenderer(pattern: pattern)
        if pattern.backing != nil { renderer.loadBacking(backing) }
        renderer.send(.setPlaying(true))
        let frames = pattern.timing.loopFrames
        let chunk = 4096
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: PlayRenderer.format, maximumFrameCount: AVAudioFrameCount(chunk))
        let node = renderer.sourceNode()
        let reverb = PlayReverb.unit(amount: amount)
        engine.attach(node)
        engine.attach(reverb)
        engine.connect(node, to: reverb, format: PlayRenderer.format)
        engine.connect(reverb, to: engine.outputNode, format: PlayRenderer.format)
        try engine.start()
        defer { engine.stop() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: AVAudioFrameCount(chunk)),
            let channels = buffer.floatChannelData, buffer.format.channelCount >= 2
        else { throw BounceError.noBuffer }
        var samples = [Float](repeating: 0, count: frames)
        for pass in 0..<max(1, passes) {
            let keep = pass == max(1, passes) - 1
            var done = 0
            while done < frames {
                guard try engine.renderOffline(AVAudioFrameCount(min(chunk, frames - done)), to: buffer) == .success
                else { throw BounceError.stopped }
                let count = Int(buffer.frameLength)
                guard count > 0 else { throw BounceError.stopped }
                if keep {
                    for index in 0..<count { samples[done + index] = 0.5 * (channels[0][index] + channels[1][index]) }
                }
                done += count
            }
        }
        return Audio(samples: samples, sampleRate: PlayTiming.sampleRate)
    }
}
