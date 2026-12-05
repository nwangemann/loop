/// A play pattern as audio: one pass of the loop, ready to save, share or analyse.
public enum PlayBounce {
    /// One loop of `pattern` in mono at the engine's rate, exactly `timing.loopFrames` long.
    ///
    /// The loop is played `passes` times and the last is kept, so a sound that rings past the
    /// loop's end is there at its start, and the audio repeats without a gap, as the pattern
    /// does when it plays. The metronome is left out; muted layers are silent.
    public static func render(_ pattern: PlayPattern, passes: Int = 2) -> Audio {
        var engine = PlayEngine(pattern: pattern)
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
}
