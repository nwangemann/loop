import Foundation
import Testing

@testable import LoopCore

@Suite struct LoopAnalyzerTests {
    @Test func matchesSoundscapeOnTheFixtureLoop() async throws {
        let want = Expected.shared.analysis
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))

        #expect(abs((analysis.tempo ?? 0) - want.tempo) < 1e-9)
        #expect(analysis.tempoCandidates.first?.beats == 16)
        #expect(analysis.beats?.count == want.beats.count)
        #expect(analysis.downbeats == want.downbeats)
        #expect(analysis.beatsPerBar == 4)

        let chords = try #require(analysis.chords)
        #expect(chords.map(\.name) == ["C", "G", "Am", "F"])
        #expect(chords.count == want.chords.count)
        for (got, want) in zip(chords, want.chords) {
            #expect(abs(got.start - want.start) < 1e-9)
            #expect(abs(got.end - want.end) < 1e-9)
        }

        let key = try #require(analysis.keys?.first)
        #expect(key.tonic == want.keys[0].tonic)
        #expect(key.mode == want.keys[0].mode)
        #expect(key.name == "C major")
        #expect(analysis.numerals?.map(\.numeral) == want.numerals.map(\.numeral))
        #expect(analysis.numeral(at: chords[2].start) == "vi")
    }

    /// Four bars cannot settle the key, and C major only just beats its relative minor: the key is
    /// shown as a guess, with the rival named.
    @Test func offersTheKeyAsAGuessWithItsRival() async throws {
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))
        let key = try #require(analysis.keys?.first)
        #expect(key.lowConfidence == true)
        #expect(key.rival?.name == "A minor")
        #expect(key.rival?.note?.contains("relative minor") == true)
        #expect(analysis.keyIsAGuess)
        #expect(analysis.keyCaveat == "A guess: short loops rarely settle the key")
    }

    @Test func namesATempoReading() {
        let reading = LoopAnalysis.TempoCandidate(beats: 16, bars: 4, beatsPerBar: 4, bpm: 119.6, score: 1)
        #expect(reading.label == "120 BPM · 4 bars of 4")
        let single = LoopAnalysis.TempoCandidate(beats: 3, bars: 1, beatsPerBar: 3, bpm: 90, score: 1)
        #expect(single.label == "90 BPM · 1 bar of 3")
    }

    @Test func listsTheFixtureLoopsReadingsBestFirst() async throws {
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))
        let labels = analysis.tempoCandidates.prefix(4).map(\.label)
        #expect(Array(labels.prefix(2)) == ["120 BPM · 4 bars of 4", "60 BPM · 2 bars of 4"])
        // These two score almost the same; their order is not part of the contract.
        #expect(Set(labels.dropFirst(2)) == ["180 BPM · 8 bars of 3", "90 BPM · 4 bars of 3"])
    }

    @Test func takesTheBeatCountFromThePlayer() async throws {
        let analyzer = try LoopAnalyzer()
        let analysis = try await analyzer.analyze(Signal.loopFeatures(fixtureLoop), beats: 8)
        #expect(abs((analysis.tempo ?? 0) - 60) < 1e-9)
        #expect(analysis.beats?.count == 8)
        #expect(analysis.tempoCandidates.isEmpty)
    }

    @Test func analysesAnEmptyLoopAsNothing() async throws {
        let features = Signal.loopFeatures(Audio(samples: [], sampleRate: 48_000))
        let analysis = try await LoopAnalyzer().analyze(features)
        #expect(analysis.chords == nil)
        #expect(analysis.tempoCandidates.isEmpty)
    }

    /// The budget of the gate: a 16-second loop recorded at 48 kHz analysed in under a second.
    /// JavaScriptCore runs without a JIT here as it does inside an iOS app; this build is
    /// unoptimised, so the app is faster still.
    @Test func analysesASixteenSecondLoopInUnderASecond() async throws {
        let loop = strummedLoop(bars: 8, sampleRate: 48_000)
        let analyzer = try LoopAnalyzer()
        _ = try await analyzer.analyze(Signal.loopFeatures(strummedLoop(bars: 1, sampleRate: 48_000)))

        let clock = ContinuousClock()
        var features: LoopFeatures?
        let signal = clock.measure { features = Signal.loopFeatures(loop) }
        var analysis: LoopAnalysis?
        let theory = try await clock.measure { analysis = try await analyzer.analyze(features!) }
        print("16 s loop at 48 kHz: features \(signal), theory \(theory)")
        #expect(analysis?.chords?.count == 8)
        #expect(signal + theory < .seconds(1))
    }
}
