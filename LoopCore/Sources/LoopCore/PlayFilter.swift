import Foundation

/// A two-pole state-variable filter (trapezoidal integration), which stays stable while its
/// cutoff moves. One instance filters one stream of samples.
public struct PlayFilter: Sendable {
    public enum Mode: Sendable {
        case lowPass, bandPass, highPass
    }

    public var mode: Mode
    private var a1 = 0.0
    private var a2 = 0.0
    private var a3 = 0.0
    private var k = 1.0
    private var ic1 = 0.0
    private var ic2 = 0.0

    public init(mode: Mode = .lowPass, cutoff: Double = 1000, q: Double = 0.7, sampleRate: Double = PlayTiming.sampleRate) {
        self.mode = mode
        tune(cutoff: cutoff, q: q, sampleRate: sampleRate)
    }

    /// Move the cutoff (held between 20 Hz and 0.45 of the sample rate) and the resonance.
    public mutating func tune(cutoff: Double, q: Double, sampleRate: Double = PlayTiming.sampleRate) {
        let g = tan(.pi * min(max(cutoff, 20), 0.45 * sampleRate) / sampleRate)
        k = 1 / max(q, 0.1)
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    /// Forget what has passed through, so the next sound starts from rest.
    public mutating func reset() {
        ic1 = 0
        ic2 = 0
    }

    public mutating func process(_ x: Double) -> Double {
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        switch mode {
        case .lowPass: return v2
        case .bandPass: return v1
        case .highPass: return x - k * v1 - v2
        }
    }
}
