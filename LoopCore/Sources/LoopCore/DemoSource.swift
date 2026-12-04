import Foundation

/// A stand-in for the microphone: a guitar-like progression (a chord a bar at 120 BPM, struck on
/// every beat) with a little noise. The app records from it when launched with `-demoInput 1`, so
/// the whole path can be run where there is nothing to play into.
public enum DemoSource {
    public enum Progression: String, Sendable {
        /// C – G – Am – F, all in C major. The default.
        case pop
        /// C – F – Fm – C: the F minor is borrowed from C minor (`-demoProgression borrowed`).
        case borrowed

        var bars: [(root: Int, minor: Bool)] {
            switch self {
            case .pop: [(0, false), (7, false), (9, true), (5, false)]
            case .borrowed: [(0, false), (5, false), (5, true), (0, false)]
            }
        }
    }

    public static let bpm = 120.0
    /// Seconds in a bar.
    public static let bar = 4 * 60 / bpm

    /// `seconds` of the progression, starting on the first beat of its first bar.
    public static func samples(seconds: Double, sampleRate: Double, progression: Progression = .pop) -> [Float] {
        let bars = progression.bars
        let beat = 60 / bpm
        var seed: UInt32 = 12345
        return (0..<max(0, Int((seconds * sampleRate).rounded()))).map { i in
            let time = Double(i) / sampleRate
            let chord = bars[Int(time / bar) % bars.count]
            let t = time.truncatingRemainder(dividingBy: beat)
            var value = 0.0
            for midi in [48 + chord.root, 60 + chord.root + (chord.minor ? 3 : 4), 60 + chord.root + 7] {
                value += sin(2 * .pi * 440 * pow(2, Double(midi - 69) / 12) * t)
            }
            seed = seed &* 1_664_525 &+ 1_013_904_223
            // A short attack so each strum starts from silence.
            let envelope = min(1, t / 0.003) * exp(-4 * t)
            return Float(value / 3 * envelope * 0.6 + 0.01 * (Double(seed) / 4_294_967_296 - 0.5))
        }
    }
}
