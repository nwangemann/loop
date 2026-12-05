import Foundation
import Testing

@testable import LoopCore

/// A theory that answers at once with a made-up analysis of the beats asked for (16 when the
/// analysis chooses), or holds each run until released, so a test decides when runs finish.
private actor FakeTheory: LoopTheory {
    struct Call: Equatable {
        let beats: Int?
        let beatsPerBar: Int?
        let corrections: Corrections
    }

    struct Broken: Error {}

    private(set) var calls: [Call] = []
    private var holding = false
    private var held: [CheckedContinuation<Void, Never>] = []
    private var fails = false

    func hold() { holding = true }

    func release() {
        holding = false
        for run in held { run.resume() }
        held = []
    }

    func fail() { fails = true }

    func analyze(
        _ features: LoopFeatures, beats: Int?, beatsPerBar: Int?, corrections: Corrections
    ) async throws -> LoopAnalysis {
        calls.append(Call(beats: beats, beatsPerBar: beatsPerBar, corrections: corrections))
        if holding { await withCheckedContinuation { held.append($0) } }
        if fails { throw Broken() }
        return try fakeAnalysis(beats: beats ?? 16, beatsPerBar: beatsPerBar ?? 4, key: corrections.key)
    }

    func chordNames(in key: Corrections.KeyChoice) -> [ChordName] {
        [ChordName(root: key.tonic, quality: "maj", name: "tonic \(key.tonic)")]
    }

    /// Waits until `count` runs have started.
    func started(_ count: Int) async {
        while calls.count < count { await Task.yield() }
    }
}

/// An analysis with `beats` beats and four one-second chords, in `key` (C major when nil), whose
/// readings are 16 and 8 beats.
private func fakeAnalysis(beats: Int, beatsPerBar: Int, key: Corrections.KeyChoice?) throws -> LoopAnalysis {
    let tonic = key?.tonic ?? 0
    let mode = key?.mode ?? "major"
    let json: [String: Any] = [
        "beats": (0..<beats).map { Double($0) * 4 / Double(beats) },
        "beatsPerBar": beatsPerBar,
        "keys": [["tonic": tonic, "mode": mode, "name": "\(tonic) \(mode)"]],
        "chords": (0..<4).map { ["start": Double($0), "end": Double($0 + 1), "name": "chord \($0)"] },
        "tempoCandidates": [16, 8].map {
            ["beats": $0, "bars": $0 / 4, "beatsPerBar": 4, "bpm": Double($0) * 15, "score": 1.0 / Double($0)]
        },
    ]
    return try JSONDecoder().decode(LoopAnalysis.self, from: JSONSerialization.data(withJSONObject: json))
}

private let silence = Audio(samples: [0, 0, 0, 0], sampleRate: 1)

private func stubFeatures(_ audio: Audio) -> LoopFeatures {
    LoopFeatures(
        length: audio.duration, chroma: Chromagram(values: [], hop: 0.1), onsets: OnsetEnvelope(values: [], hop: 0.1))
}

@MainActor
@Suite struct LoopReadingTests {
    private let theory = FakeTheory()
    private let reading: LoopReading
    /// Results handed over to keep, as beat counts.
    private let reported = Reported()

    final class Reported {
        var beats: [Int] = []
        var corrections: [Corrections] = []
        var failures = 0
    }

    init() {
        reading = LoopReading(theory: theory, features: stubFeatures)
        let reported = reported
        reading.onResult = { result, corrections in
            reported.beats.append(result.beats?.count ?? 0)
            reported.corrections.append(corrections)
        }
        reading.onFailure = { _ in reported.failures += 1 }
    }

    @Test func readsANewLoopAndListsItsReadings() async throws {
        reading.read(silence)
        #expect(reading.isWorking)
        await reading.settled()

        #expect(!reading.isWorking)
        #expect(reading.analysis?.beats?.count == 16)
        #expect(reading.readings.map(\.beats) == [16, 8])
        #expect(reading.chordName(root: 0, quality: "maj") == "tonic 0")
        #expect(reading.milliseconds != nil)
        #expect(reported.beats == [16])
        #expect(await theory.calls.map(\.beats) == [nil])
    }

    /// A saved loop opens in two passes: the first lists the readings, the second reads it as it
    /// was saved. Only the second is shown and reported.
    @Test func opensASavedLoopAsItsReading() async throws {
        let saved = Corrections(key: .init(tonic: 9, mode: "minor"))
        reading.read(silence, as: .init(beats: 8, beatsPerBar: 4), corrections: saved)
        await reading.settled()

        let calls = await theory.calls
        #expect(calls.map(\.beats) == [nil, 8])
        #expect(calls.allSatisfy { $0.corrections == saved })
        #expect(reading.readings.map(\.beats) == [16, 8])
        #expect(reading.analysis?.beats?.count == 8)
        #expect(reading.corrections == saved)
        #expect(reading.chordName(root: 9, quality: "maj") == "tonic 9")
        #expect(reported.beats == [8])
        #expect(reported.corrections == [saved])
    }

    /// A request waits for the run before it. A run superseded while it ran is not shown or
    /// reported, and the next run keeps the reading chosen before it.
    @Test func rerunsInOrderAndDropsARunSupersededWhileRunning() async throws {
        reading.read(silence)
        await reading.settled()
        await theory.hold()

        reading.scaleBeats(by: 2)
        await theory.started(2)
        let key = Corrections.KeyChoice(tonic: 7, mode: "major")
        reading.setKey(key)
        #expect(reading.isWorking)
        await theory.release()
        await reading.settled()

        let calls = await theory.calls
        #expect(calls.map(\.beats) == [nil, 32, 32])
        #expect(calls.map(\.corrections.key) == [nil, nil, key])
        #expect(reading.analysis?.beats?.count == 32)
        #expect(reading.analysis?.keys?.first?.tonic == 7)
        #expect(reported.beats == [16, 32])
        #expect(reported.corrections.last?.key == key)
    }

    /// Requests queued behind a running one that a newer request supersedes never run.
    @Test func skipsARequestSupersededBeforeItRan() async throws {
        reading.read(silence)
        await reading.settled()
        await theory.hold()

        reading.setKey(.init(tonic: 2, mode: "major"))
        await theory.started(2)
        reading.setKey(.init(tonic: 4, mode: "major"))
        reading.setKey(.init(tonic: 5, mode: "major"))
        await theory.release()
        await reading.settled()

        let calls = await theory.calls
        #expect(calls.map(\.corrections.key?.tonic) == [nil, 2, 5])
        #expect(reading.analysis?.keys?.first?.tonic == 5)
        #expect(reported.corrections.map(\.key?.tonic) == [nil, 5])
    }

    /// A chord fix is kept by time, so a reading at another tempo still applies it.
    @Test func aChordFixSurvivesAReadingChange() async throws {
        reading.read(silence)
        await reading.settled()

        reading.setChord(1, to: .init(root: 5, quality: "min"))
        await reading.settled()
        let other = try #require(reading.readings.first { $0.beats == 8 })
        reading.choose(other)
        await reading.settled()

        let fix = Corrections.ChordFix(time: 1.5, root: 5, quality: "min")
        #expect(reading.corrections.chords == [fix])
        let last = try #require(await theory.calls.last)
        #expect(last.beats == 8)
        #expect(last.corrections.chords == [fix])
        #expect(reading.isCurrent(other))

        reading.resetChord(1)
        await reading.settled()
        #expect(reading.corrections.chords.isEmpty)
        #expect(await theory.calls.last?.beats == 8)
    }

    /// Work on a loop that was cleared lands nowhere.
    @Test func clearingDropsTheRunningRead() async throws {
        await theory.hold()
        reading.read(silence)
        await theory.started(1)
        reading.clear()
        await theory.release()
        await reading.settled()

        #expect(reading.analysis == nil)
        #expect(reading.readings.isEmpty)
        #expect(reading.milliseconds == nil)
        #expect(reported.beats.isEmpty)
    }

    @Test func reportsAFailedRun() async throws {
        await theory.fail()
        reading.read(silence)
        await reading.settled()

        #expect(reported.failures == 1)
        #expect(reading.analysis == nil)
        #expect(!reading.isWorking)
    }

    @Test func scalingNeedsAWholeBeatCount() async throws {
        #expect(!reading.canScaleBeats(by: 2))
        reading.read(silence)
        await reading.settled()
        #expect(reading.canScaleBeats(by: 0.5))
        #expect(reading.canScaleBeats(by: 2))
    }
}
