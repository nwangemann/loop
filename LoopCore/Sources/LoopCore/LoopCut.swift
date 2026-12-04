import Foundation

/// Cuts a loop out of a longer recording at the player's two taps.
///
/// A tap is never exactly on the note, and a loop that starts or ends mid-note clicks at the
/// seam. So each tap moves to the note start nearest it (within `onsetWindow`), and the last few
/// milliseconds of the loop cross-fade into the sound just before its start: when playback
/// wraps, the wave carries on as it did the first time round.
public struct LoopCut: Sendable, Equatable {
    /// How far a tap may move to reach a note start, in seconds either way.
    public var onsetWindow = 0.06
    /// Length of the cross-fade at the seam, in seconds.
    public var crossfade = 0.010
    /// The cut sits this long before the note start, so the attack is whole.
    public var lead = 0.002
    /// A rise in level smaller than this share of the loudest level near the tap is not a note start.
    public var onsetThreshold = 0.25

    public init() {}

    public struct Result: Sendable, Equatable {
        public let samples: [Float]
        /// Where the loop starts and ends in the recording, in samples.
        public let start: Int
        public let end: Int
    }

    /// Cut the loop between two taps, given in seconds from the start of `recording`. Nil when
    /// the taps leave no audio between them.
    public func cut(_ recording: [Float], sampleRate: Double, from startTap: Double, to endTap: Double) -> Result? {
        let start = snap(recording, sampleRate: sampleRate, tap: startTap)
        let end = min(recording.count, snap(recording, sampleRate: sampleRate, tap: endTap))
        guard start >= 0, end - start > 1 else { return nil }
        var samples = Array(recording[start..<end])

        let fade = min(Int(crossfade * sampleRate), start, samples.count / 2)
        for i in 0..<fade {
            // Ends on the sample just before the loop's start.
            let weight = Float(i + 1) / Float(fade)
            let tail = samples.count - fade + i
            samples[tail] = samples[tail] * (1 - weight) + recording[start - fade + i] * weight
        }
        return Result(samples: samples, start: start, end: end)
    }

    /// The sample to cut at for a tap: just before the clearest note start within the window
    /// around it, or the tap itself when nothing there starts clearly.
    ///
    /// The level is the peak of each millisecond. A note start is where the peak of the next
    /// `span` rises most above the peak of the `span` before; the cut goes where the level first
    /// climbs a tenth of the way up that rise, so it does not depend on how fast the note swells.
    func snap(_ recording: [Float], sampleRate: Double, tap: Double) -> Int {
        let tapSample = min(max(0, Int((tap * sampleRate).rounded())), recording.count)
        let block = max(1, Int(0.001 * sampleRate))
        let span = 15
        let reach = Int(onsetWindow * sampleRate) + span * block
        let from = max(0, tapSample - reach)
        let count = (min(recording.count, tapSample + reach) - from) / block
        guard onsetWindow > 0, count > 2 * span else { return tapSample }

        let levels = (0..<count).map { index -> Float in
            var peak: Float = 0
            for i in (from + index * block)..<(from + (index + 1) * block) { peak = max(peak, abs(recording[i])) }
            return peak
        }
        var best = span
        var bestRise: Float = 0
        var floor: Float = 0
        for index in span...(count - span) {
            let before = levels[(index - span)..<index].max() ?? 0
            let after = levels[index..<(index + span)].max() ?? 0
            if after - before > bestRise {
                bestRise = after - before
                best = index
                floor = before
            }
        }
        guard bestRise > Float(onsetThreshold) * (levels.max() ?? 0), bestRise > 0 else { return tapSample }
        let onset = (best..<count).first { levels[$0] > floor + 0.1 * bestRise } ?? best
        return max(0, from + onset * block - Int(lead * sampleRate))
    }
}
