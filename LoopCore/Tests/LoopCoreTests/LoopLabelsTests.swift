import Foundation
import Testing

@testable import LoopCore

@Suite struct LoopLabelsTests {
    /// The fixture loop's analysis comes out in the shape of soundscape's ground truth.
    @Test func labelsTheFixtureLoop() async throws {
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))
        let labels = try #require(analysis.truth)
        #expect(labels.style == "loop")
        #expect(labels.bpm == analysis.tempo)
        #expect(labels.beatsPerBar == 4)
        #expect(labels.beatAudible)
        #expect(abs(labels.duration - fixtureLoop.duration) < 1e-9)
        // The loop's end closes the last bar.
        #expect(labels.beats == (analysis.beats ?? []) + [labels.duration])
        #expect(labels.downbeats == (analysis.downbeats ?? []) + [labels.duration])
        #expect(labels.keys.map(\.name) == ["C major"])
        #expect(labels.chords.map(\.label) == ["C:maj", "G:maj", "A:min", "F:maj"])
        #expect(labels.chords.map(\.numeral) == ["I", "V", "vi", "IV"])
        #expect(labels.chords.allSatisfy { $0.key == "C major" })
    }

    /// Corrections are in the labels: a corrected loop is a labelled recording.
    @Test func labelsCarryTheCorrections() async throws {
        let features = Signal.loopFeatures(fixtureLoop)
        let analyzer = try LoopAnalyzer()
        let detected = try await analyzer.analyze(features)
        let chords = try #require(detected.chords)
        let corrections = Corrections(
            key: .init(tonic: 9, mode: "minor"),
            chords: [.init(time: (chords[1].start + chords[1].end) / 2, root: 4, quality: "min")])
        let analysis = try await analyzer.analyze(features, corrections: corrections)
        let labels = try #require(analysis.truth)
        #expect(labels.keys.map(\.name) == ["A minor"])
        #expect(labels.chords.map(\.label) == ["C:maj", "E:min", "A:min", "F:maj"])
        #expect(labels.chords[2].numeral == "i")
    }

    /// The JSON has every field soundscape's evaluation reads, named as it names them.
    @Test func jsonHasGroundTruthFields() async throws {
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(fixtureLoop))
        let data = try #require(analysis.truth).json(named: "C major 120 BPM")
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(
            Set(object.keys) == [
                "id", "title", "style", "bpm", "beatsPerBar", "beatAudible", "duration", "beats", "downbeats",
                "keys", "chords",
            ])
        #expect(object["id"] as? String == "C major 120 BPM")
        let chord = try #require((object["chords"] as? [[String: Any]])?.first)
        #expect(Set(chord.keys) == ["start", "end", "label", "root", "quality", "numeral", "key"])
        let key = try #require((object["keys"] as? [[String: Any]])?.first)
        #expect(Set(key.keys) == ["start", "end", "name", "tonic", "mode"])
    }
}
