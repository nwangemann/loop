import Foundation
import Testing

@testable import LoopCore

/// The Swift signal code against soundscape's TypeScript on the same loop.
@Suite struct SignalParityTests {
    let expected = Expected.shared

    @Test func downsamplingMatches() {
        let low = Signal.downsample(fixtureLoop)
        #expect(low.sampleRate == expected.downsampled.sampleRate)
        #expect(low.samples.count == expected.downsampled.length)
        for (i, want) in expected.downsampled.head.enumerated() {
            #expect(abs(Double(low.samples[i]) - want) < 1e-6, "sample \(i)")
        }
    }

    @Test func chromagramMatches() {
        let chroma = Signal.loopFeatures(fixtureLoop).chroma
        #expect(abs(chroma.hop - expected.chroma.hop) < 1e-12)
        #expect(chroma.frameCount == expected.chroma.frames.count)
        let want = expected.chroma.frames.flatMap { $0 }
        let scale = want.max() ?? 1
        var worst = 0.0
        for (got, want) in zip(chroma.values, want) { worst = max(worst, abs(got - want)) }
        #expect(worst < 1e-5 * scale, "largest difference \(worst) against a peak of \(scale)")
    }

    @Test func onsetEnvelopeMatches() {
        let onsets = Signal.loopFeatures(fixtureLoop).onsets
        #expect(abs(onsets.hop - expected.onsets.hop) < 1e-12)
        #expect(onsets.values.count == expected.onsets.values.count)
        var worst = 0.0
        for (got, want) in zip(onsets.values, expected.onsets.values) { worst = max(worst, abs(got - want)) }
        // Values have unit deviation.
        #expect(worst < 1e-4, "largest difference \(worst)")
    }

    @Test func audioAtTheAnalysisRateIsLeftAlone() {
        let audio = Audio(samples: [0.1, 0.2, 0.3], sampleRate: 11_025)
        #expect(Signal.downsample(audio) == audio)
    }

    /// One second of 441 Hz is a whole number of periods: wrapped, the first samples match one
    /// period later, where the plain filter reads silence before the start.
    @Test func downsamplingCanWrapAcrossTheEnds() {
        let samples = (0..<44_100).map { Float(sin(2 * Double.pi * 441 * Double($0) / 44_100)) }
        let audio = Audio(samples: samples, sampleRate: 44_100)
        let plain = Signal.downsample(audio).samples
        let wrapped = Signal.downsample(audio, wrap: true).samples
        #expect(wrapped.count == plain.count)
        #expect(abs(wrapped[0] - wrapped[25]) < 5e-4)
        #expect(abs(plain[0] - plain[25]) > 0.01)
        #expect(abs(wrapped[plain.count / 2] - plain[plain.count / 2]) < 1e-6)
    }

    @Test func silenceGivesAFlatEnvelope() {
        let features = Signal.loopFeatures(Audio(samples: [Float](repeating: 0, count: 24_000), sampleRate: 48_000))
        #expect(features.length == 0.5)
        #expect(features.onsets.values.allSatisfy { $0 == 0 })
        #expect(features.chroma.values.allSatisfy { $0 == 0 })
    }
}
