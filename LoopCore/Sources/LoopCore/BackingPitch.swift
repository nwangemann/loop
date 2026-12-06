import AVFAudio
import Synchronization

/// A recorded loop moved up or down in pitch without a change of length, so it still fills one
/// pass of the pattern it plays under. Worked out once, away from the audio thread, by the
/// system's pitch unit rendering offline; the play engine is then given the result like any loop.
public enum BackingPitch {
    public enum PitchError: Error {
        case noFormat
        case noBuffer
        case stopped
    }

    /// `samples` (mono, at `sampleRate`) sounding `semitones` higher, the same number of samples
    /// long. The audio is fed round and round as the loop it is, and a pass is let go by before
    /// one is kept, so the start of the result carries on from its end as the original's does.
    /// Nothing to move, or nothing to move it by, gives the samples back as they are.
    public static func shifted(_ samples: [Float], sampleRate: Double, semitones: Int) throws -> [Float] {
        guard semitones != 0, !samples.isEmpty, sampleRate > 0 else { return samples }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw PitchError.noFormat
        }
        let chunk = 4096
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: AVAudioFrameCount(chunk))
        let source = loopNode(samples, format: format)
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = Float(semitones) * 100
        pitch.rate = 1
        engine.attach(source)
        engine.attach(pitch)
        engine.connect(source, to: pitch, format: format)
        engine.connect(pitch, to: engine.outputNode, format: format)
        try engine.start()
        defer { engine.stop() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: AVAudioFrameCount(chunk)),
            let channels = buffer.floatChannelData
        else { throw PitchError.noBuffer }

        // What comes out is behind what went in by the unit's latency: skipping that much more
        // than a whole pass puts the result's first sample where the loop's first sample is.
        let count = samples.count
        let latency = Int((pitch.auAudioUnit.latency * sampleRate).rounded())
        var skip = count + max(0, latency)
        var out = [Float](repeating: 0, count: count)
        var done = 0
        while done < count {
            guard try engine.renderOffline(AVAudioFrameCount(chunk), to: buffer) == .success else { throw PitchError.stopped }
            let got = Int(buffer.frameLength)
            guard got > 0 else { throw PitchError.stopped }
            let dropped = min(skip, got)
            skip -= dropped
            let kept = min(got - dropped, count - done)
            for index in 0..<kept { out[done + index] = channels[0][dropped + index] }
            done += kept
        }
        return out
    }

    /// A node that plays `samples` round and round. Built here, outside any actor, because the
    /// engine calls its block on a thread of its own choosing.
    private nonisolated static func loopNode(_ samples: [Float], format: AVAudioFormat) -> AVAudioSourceNode {
        let position = Mutex(0)
        return AVAudioSourceNode(format: format) { _, _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            position.withLock { position in
                for index in 0..<Int(frames) {
                    out[index] = samples[position]
                    position += 1
                    if position == samples.count { position = 0 }
                }
            }
            return noErr
        }
    }
}
