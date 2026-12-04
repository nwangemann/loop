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

    /// A chord from the parallel minor gets an explanation and its teaching card.
    @Test func explainsABorrowedChord() async throws {
        let rate = 48_000.0
        let loop = demoLoop(bars: 4, sampleRate: rate, progression: .borrowed)
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(loop))
        let key = try #require(analysis.keys?.first)
        #expect(key.name == "C major")
        #expect(key.lowConfidence == false)
        #expect(analysis.chords?.map(\.name) == ["C", "F", "Fm", "C"])

        let explanation = try #require(analysis.explanation(forChord: 2))
        #expect(explanation.kind == "borrowed")
        #expect(explanation.title == "iv borrowed from C minor")
        #expect(explanation.chords == [2])
        let card = try #require(explanation.card)
        #expect(card.id == "borrowed")
        #expect(card.title == "Borrowing a chord from the parallel key")
        #expect(card.example.map(\.name) == ["C", "F", "Fm", "C"])
        #expect(analysis.explanation(forChord: 0) == nil)
    }

    /// The fixture loop is all in key: soundscape explains the key only, without a card.
    @Test func explainsOnlyTheKeyOfAnInKeyLoop() async throws {
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))
        let explanations = try #require(analysis.explanations)
        #expect(explanations.count == 1)
        #expect(explanations.first?.kind == "key")
        #expect(explanations.first?.card == nil)
        #expect(analysis.keyExplanation != nil)
        #expect((0..<4).allSatisfy { analysis.explanation(forChord: $0) == nil })
    }

    /// A key the player sets replaces the detected one: the numerals are counted from it, it is no
    /// longer a guess, and it holds when the loop is read at another tempo.
    @Test func takesTheKeyThePlayerSets() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let corrections = Corrections(key: .init(tonic: 9, mode: "minor"))
        let analysis = try await analyzer.analyze(features, corrections: corrections)

        let key = try #require(analysis.keys?.first)
        #expect(key.name == "A minor")
        #expect(key.userSet == true)
        #expect(key.rival == nil)
        #expect(!analysis.keyIsAGuess)
        #expect(analysis.keyCaveat == nil)
        let chords = try #require(analysis.chords)
        #expect(chords.map(\.name) == ["C", "G", "Am", "F"])
        #expect(analysis.numeral(at: chords[2].start) == "i")
        #expect(analysis.keyExplanation?.title.contains("A minor") == true)
        // The readings are still listed: they come from the detection, not the key.
        #expect(analysis.tempoCandidates.first?.beats == 16)

        let halved = try await analyzer.analyze(features, beats: 8, corrections: corrections)
        #expect(halved.keys?.first?.name == "A minor")
        #expect(abs((halved.tempo ?? 0) - 60) < 1e-9)
    }

    @Test func namesEveryKeyThePlayerCanChoose() async throws {
        let names = try await LoopAnalyzer().keyNames()
        #expect(names.count == 24)
        #expect(names.first?.name == "C major")
        #expect(names.contains { $0.tonic == 3 && $0.mode == "major" && $0.name == "Eb major" })
        #expect(names.contains { $0.tonic == 9 && $0.mode == "minor" && $0.name == "A minor" })
    }

    /// The fix for the chord at `index` of `analysis`: the middle of its span.
    private func fix(_ analysis: LoopAnalysis, _ index: Int, root: Int?, quality: String?) throws -> Corrections.ChordFix {
        let chord = try #require(analysis.chords?[index])
        return .init(time: (chord.start + chord.end) / 2, root: root, quality: quality)
    }

    /// A chord the player sets replaces the detected one, and the numerals follow it.
    @Test func takesAChordThePlayerSets() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let detected = try await analyzer.analyze(features)
        let corrections = Corrections(chords: [try fix(detected, 1, root: 4, quality: "min")])
        let analysis = try await analyzer.analyze(features, corrections: corrections)

        let chords = try #require(analysis.chords)
        #expect(chords.map(\.name) == ["C", "Em", "Am", "F"])
        #expect(chords[1].userSet == true)
        #expect(chords[1].chord == .init(root: 4, quality: "min"))
        #expect(chords[0].userSet != true)
        #expect(analysis.numeral(at: chords[1].start) == "iii")

        // "No chord".
        let silent = try await analyzer.analyze(
            features, corrections: Corrections(chords: [try fix(detected, 1, root: nil, quality: nil)]))
        #expect(silent.chords?[1].name == "N.C.")
        #expect(silent.chords?[1].chord == nil)
    }

    /// A chord set equal to its neighbour shares its numeral: the theory reads one held chord.
    @Test func aChordSetLikeItsNeighbourSharesItsNumeral() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let detected = try await analyzer.analyze(features)
        let analysis = try await analyzer.analyze(
            features, corrections: Corrections(chords: [try fix(detected, 1, root: 0, quality: "maj")]))
        let chords = try #require(analysis.chords)
        #expect(chords.map(\.name) == ["C", "C", "Am", "F"])
        #expect(analysis.numerals?.count == 3)
        #expect(analysis.numeral(at: chords[0].start) == "I")
        #expect(analysis.numeral(at: chords[1].start) == "I")
        #expect(analysis.numeral(at: chords[2].start) == "vi")
    }

    /// Setting the borrowed chord back into the key takes its teaching card away.
    @Test func aCorrectedChordLosesItsExplanation() async throws {
        let rate = 48_000.0
        let loop = demoLoop(bars: 4, sampleRate: rate, progression: .borrowed)
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(loop)
        let detected = try await analyzer.analyze(features)
        #expect(detected.explanation(forChord: 2) != nil)
        let analysis = try await analyzer.analyze(
            features, corrections: Corrections(chords: [try fix(detected, 2, root: 5, quality: "maj")]))
        #expect(analysis.chords?[2].name == "F")
        #expect(analysis.explanation(forChord: 2) == nil)
    }

    /// Two corrected chords that fit G major better than C major bring G major up as a suggestion;
    /// a key the player set is left alone.
    @Test func suggestsTheKeyTheCorrectionsPointTo() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let detected = try await analyzer.analyze(features)
        #expect(detected.keySuggestion == nil)
        let fixes = [try fix(detected, 2, root: 2, quality: "maj"), try fix(detected, 3, root: 4, quality: "min")]
        let analysis = try await analyzer.analyze(features, corrections: Corrections(chords: fixes))
        #expect(analysis.chords?.map(\.name) == ["C", "G", "D", "Em"])
        #expect(analysis.keySuggestion?.name == "G major")

        let settled = try await analyzer.analyze(
            features, corrections: Corrections(key: .init(tonic: 0, mode: "major"), chords: fixes))
        #expect(settled.keySuggestion == nil)
    }

    /// A chord fix is kept by its time in the loop, so it holds when the loop is read at another
    /// tempo.
    @Test func aChordFixHoldsAtAnotherTempo() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let detected = try await analyzer.analyze(features)
        let corrections = Corrections(chords: [try fix(detected, 1, root: 4, quality: "min")])
        let halved = try await analyzer.analyze(features, beats: 8, corrections: corrections)
        #expect(halved.chords?.map(\.name) == ["C", "Em", "Am", "F"])
    }

    @Test func namesEveryChordInTheKey() async throws {
        let analyzer = try LoopAnalyzer()
        let inC = try await analyzer.chordNames(in: .init(tonic: 0, mode: "major"))
        #expect(inC.count == 12 * 11)
        #expect(inC.first { $0.root == 9 && $0.quality == "min" }?.name == "Am")
        #expect(inC.first { $0.root == 7 && $0.quality == "7" }?.name == "G7")
        let inF = try await analyzer.chordNames(in: .init(tonic: 5, mode: "major"))
        #expect(inF.first { $0.root == 10 && $0.quality == "maj" }?.name == "Bb")
    }

    /// A root out of the key is spelled as its numeral is: bIII, bVI and bVII in C take flats,
    /// #IV takes a sharp, whatever the quality.
    @Test func spellsRootsOutOfTheKeyByTheirNumeral() async throws {
        let analyzer = try LoopAnalyzer()
        let inC = try await analyzer.chordNames(in: .init(tonic: 0, mode: "major"))
        func name(_ names: [ChordName], _ root: Int, _ quality: String) -> String? {
            names.first { $0.root == root && $0.quality == quality }?.name
        }
        #expect(name(inC, 1, "maj") == "Db")
        #expect(name(inC, 3, "maj") == "Eb")
        #expect(name(inC, 6, "dim") == "F#°")
        #expect(name(inC, 8, "maj") == "Ab")
        #expect(name(inC, 10, "7") == "Bb7")
        let inAMinor = try await analyzer.chordNames(in: .init(tonic: 9, mode: "minor"))
        #expect(name(inAMinor, 10, "maj") == "Bb")
        #expect(name(inAMinor, 4, "7") == "E7")
        #expect(name(inAMinor, 8, "dim") == "G#°")
    }

    /// A borrowed chord in the analysis reads as the picker writes it: Ab in C, not G#.
    @Test func namesABorrowedChordWithFlats() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let detected = try await analyzer.analyze(features)
        let corrections = Corrections(chords: [try fix(detected, 3, root: 8, quality: "maj")])
        let analysis = try await analyzer.analyze(features, corrections: corrections)
        #expect(analysis.keys?.first?.name == "C major")
        #expect(analysis.chords?.map(\.name) == ["C", "G", "Am", "Ab"])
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
        // Three bars of 4 share 4 bars of 3's beat count and outscore it (readings in 3 are
        // weighted down), which pushes 4 bars of 3 out of the first four.
        #expect(labels == ["120 BPM · 4 bars of 4", "60 BPM · 2 bars of 4", "90 BPM · 3 bars of 4", "180 BPM · 8 bars of 3"])
    }

    @Test func takesTheBeatCountFromThePlayer() async throws {
        let analyzer = try LoopAnalyzer()
        let analysis = try await analyzer.analyze(Signal.loopFeatures(fixtureLoop), beats: 8)
        #expect(abs((analysis.tempo ?? 0) - 60) < 1e-9)
        #expect(analysis.beats?.count == 8)
        #expect(analysis.tempoCandidates.isEmpty)
    }

    @Test func halfAndDoubleTimeOnlyGiveWholeBeatCountsInRange() async throws {
        let analyzer = try LoopAnalyzer()
        let features = Signal.loopFeatures(fixtureLoop)
        let sixteen = try await analyzer.analyze(features, beats: 16)
        #expect(sixteen.beatCount(scaledBy: 0.5) == 8)
        #expect(sixteen.beatCount(scaledBy: 2) == 32)

        let odd = try await analyzer.analyze(features, beats: 3)
        #expect(odd.beatCount(scaledBy: 0.5) == nil)
        #expect(odd.beatCount(scaledBy: 2) == 6)

        let one = try await analyzer.analyze(features, beats: 1)
        #expect(one.beatCount(scaledBy: 0.5) == nil)

        let most = try await analyzer.analyze(features, beats: LoopAnalysis.maxBeats)
        #expect(most.beatCount(scaledBy: 2) == nil)
        #expect(most.beatCount(scaledBy: 0.5) == LoopAnalysis.maxBeats / 2)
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
        let loop = demoLoop(bars: 8, sampleRate: 48_000)
        let analyzer = try LoopAnalyzer()
        _ = try await analyzer.analyze(Signal.loopFeatures(demoLoop(bars: 1, sampleRate: 48_000)))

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
