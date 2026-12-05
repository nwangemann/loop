import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayGeneratorsTests {
    private func drawn(_ rhythm: [Bool]) -> String {
        String(rhythm.map { $0 ? "x" : "." })
    }

    @Test func euclidSpreadsHitsEvenly() {
        #expect(drawn(PlayGenerators.euclid(hits: 3, steps: 8)) == "x..x..x.")
        #expect(drawn(PlayGenerators.euclid(hits: 4, steps: 16)) == "x...x...x...x...")
        #expect(drawn(PlayGenerators.euclid(hits: 5, steps: 8)) == "x.x.xx.x")
        #expect(drawn(PlayGenerators.euclid(hits: 3, steps: 8, rotation: 1)) == ".x..x..x")
        #expect(drawn(PlayGenerators.euclid(hits: 3, steps: 8, rotation: -1)) == "..x..x.x")
        #expect(drawn(PlayGenerators.euclid(hits: 3, steps: 8, rotation: 9)) == ".x..x..x")
    }

    @Test func euclidKeepsToWhatItIsAsked() {
        for steps in 1...16 {
            for hits in 0...steps {
                #expect(PlayGenerators.euclid(hits: hits, steps: steps, rotation: 3).filter { $0 }.count == hits)
            }
        }
        #expect(PlayGenerators.euclid(hits: 9, steps: 4) == [true, true, true, true])
        #expect(PlayGenerators.euclid(hits: -2, steps: 4) == [false, false, false, false])
        #expect(PlayGenerators.euclid(hits: 3, steps: 0).isEmpty)
    }

    @Test func aFillWritesTheRhythmInEveryBar() {
        let soft = Hit(note: 2, velocity: 40, chance: 50)
        let pattern = PlayPattern(tempo: 120, bars: 2)
            .adding(soft, track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 1)
            .adding(Hit(note: 0), track: 0, step: 1)
        let filled = pattern.filling(track: 0, note: 2, hits: 4)
        let on = filled.tracks[0].steps.indices.filter { filled.hit(track: 0, step: $0, note: 2) != nil }
        #expect(on == [0, 4, 8, 12, 16, 20, 24, 28])
        // A hit the rhythm keeps is left as it was; another drum on a step is not touched.
        #expect(filled.hit(track: 0, step: 0, note: 2) == soft)
        #expect(filled.hit(track: 0, step: 1, note: 0) != nil)
        #expect(filled.hitsInFirstBar(track: 0, note: 2) == 4)
        #expect(filled.filling(track: 0, note: 2, hits: 0).hitCount(track: 0, note: 2) == 0)
        #expect(pattern.filling(track: 7, note: 2, hits: 4) == pattern)
    }

    @Test func aFillFollowsTheMeter() {
        let filled = PlayPattern(meter: .sixEight).filling(track: 0, note: 0, hits: 2, rotation: 1)
        #expect(filled.tracks[0].steps.indices.filter { !filled.tracks[0].steps[$0].isEmpty } == [1, 7])
    }

    private var beat: PlayPattern {
        var pattern = PlayPattern(tempo: 120)
        for step in [0, 4, 8, 12] { pattern = pattern.adding(Hit(note: 0), track: 0, step: step) }
        for step in stride(from: 0, to: 16, by: 2) { pattern = pattern.adding(Hit(note: 2, velocity: 80), track: 0, step: step) }
        return pattern.adding(Hit(note: 1), track: 0, step: 4).adding(Hit(note: 1), track: 0, step: 12)
    }

    @Test func evolveIsTheSameForTheSameSeed() {
        let once = PlayGenerators.evolve(beat, track: 0, amount: 0.3, seed: 7)
        #expect(once == PlayGenerators.evolve(beat, track: 0, amount: 0.3, seed: 7))
        #expect((0..<20).contains { PlayGenerators.evolve(beat, track: 0, amount: 0.3, seed: $0) != once })
    }

    @Test func evolveAlwaysChangesSomethingAndKeepsThePatternWhole() {
        for seed in UInt64(0)..<200 {
            for amount in [0.01, 0.25, 1] {
                let evolved = PlayGenerators.evolve(beat, track: 0, amount: amount, seed: seed)
                #expect(evolved != beat)
                #expect(evolved.validated() == evolved)
                #expect(evolved.tracks[0].hitCount > 0)
                // Only the drums that were there.
                #expect(Set(evolved.tracks[0].steps.joined().map(\.note)).isSubset(of: [0, 1, 2]))
            }
        }
    }

    @Test func aSmallAmountChangesLittle() {
        func changed(_ amount: Double) -> Int {
            (UInt64(0)..<100).reduce(0) { total, seed in
                let evolved = PlayGenerators.evolve(beat, track: 0, amount: amount, seed: seed)
                return total + beat.tracks[0].steps.indices.filter { evolved.tracks[0].steps[$0] != beat.tracks[0].steps[$0] }.count
            }
        }
        #expect(changed(0.1) < changed(0.6))
        // About one hit in ten of fourteen, and a move changes two steps: under four steps a go.
        #expect(changed(0.1) < 400)
    }

    @Test func evolveLeavesTheRestAlone() {
        let pattern = beat.addingTrack().adding(Hit(note: 40), track: 1, step: 3)
        let evolved = PlayGenerators.evolve(pattern, track: 0, amount: 1, seed: 3)
        #expect(evolved.tracks[1] == pattern.tracks[1])
        #expect(PlayGenerators.evolve(pattern, track: 0, amount: 0, seed: 3) == pattern)
        #expect(PlayGenerators.evolve(pattern, track: 5, amount: 1, seed: 3) == pattern)
        #expect(PlayGenerators.evolve(PlayPattern(), track: 0, amount: 1, seed: 3) == PlayPattern())
    }

    /// A layer with one hit on every step of one note has nowhere to copy it: it still changes.
    @Test func aFullRowStillChanges() {
        let full = PlayPattern(tempo: 120).filling(track: 0, note: 2, hits: 16)
        for seed in UInt64(0)..<50 {
            let evolved = PlayGenerators.evolve(full, track: 0, amount: 0.01, seed: seed)
            #expect(evolved != full)
            #expect(evolved.tracks[0].hitCount > 0)
        }
    }
}
