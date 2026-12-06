import Foundation
import Testing

@testable import LoopCore

@Suite struct PlaySavingTests {
    private var busy: PlayPattern {
        PlayPattern(tempo: 132, meter: .sixEight, bars: 2, swing: 0.2)
            .adding(Hit(note: 0, velocity: 90), track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 7)
            .addingTrack()
            .adding(Hit(note: 45, velocity: 100, length: 4), track: 1, step: 3)
            .settingTrack(1) {
                $0.muted = true
                $0.volume = 0.5
            }
            .withKey(tonic: 9, mode: "minor")
    }

    @Test func aPatternComesBackAsItWasSaved() throws {
        let pattern = busy
        #expect(try PlayPattern.decoded(from: pattern.encoded()) == pattern)
        #expect(pattern.validated() == pattern)
        #expect(PlayPattern().validated() == PlayPattern())
    }

    @Test func aLaterFormatAndRubbishAreRefused() throws {
        var later = busy
        later.version = PlayPattern.currentVersion + 1
        #expect(throws: PlayPattern.SavingError.newerVersion(PlayPattern.currentVersion + 1)) { try PlayPattern.decoded(from: later.encoded()) }
        #expect(throws: (any Error).self) { try PlayPattern.decoded(from: Data("not a pattern".utf8)) }
    }

    /// A pattern saved before hits had a chance and a ratchet: the JSON has neither key.
    @Test func aVersionOnePatternIsRead() throws {
        let old = """
            {"version":1,"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
            "mode":"major","tracks":[{"lens":"drums","patch":0,"octave":4,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[{"note":0,"velocity":90,"length":1,"offset":0}],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]}]}
            """
        let pattern = try PlayPattern.decoded(from: Data(old.utf8))
        #expect(pattern.version == PlayPattern.currentVersion)
        #expect(pattern.tracks[0].steps[0] == [Hit(note: 0, velocity: 90)])
        #expect(pattern == PlayPattern(tempo: 120).adding(Hit(note: 0, velocity: 90), track: 0, step: 0))
    }

    @Test func chanceAndRatchetAreSavedAndHeldToTheirRanges() throws {
        let pattern = PlayPattern()
            .adding(Hit(note: 0, chance: 50, ratchet: 3), track: 0, step: 0)
            .adding(Hit(note: 1), track: 0, step: 1)
        #expect(try PlayPattern.decoded(from: pattern.encoded()) == pattern)
        // A hit without them writes no keys for them.
        #expect(!String(decoding: try PlayPattern().adding(Hit(note: 1), track: 0, step: 1).encoded(), as: UTF8.self)
            .contains("chance"))

        var damaged = pattern
        damaged.tracks[0].steps[0] = [Hit(note: 0, chance: 0, ratchet: 9), Hit(note: 1, chance: 100, ratchet: 1)]
        #expect(damaged.validated().tracks[0].steps[0] == [Hit(note: 0, chance: 1, ratchet: 4), Hit(note: 1)])
    }

    /// A damaged file must not reach the engine with a grid of the wrong shape.
    @Test func aDamagedPatternIsMadeWhole() throws {
        var damaged = busy
        damaged.tempo = 900
        damaged.bars = 99
        damaged.tonic = -1
        damaged.tracks[0].steps.removeLast(5)
        damaged.tracks[0].steps[0] = (0..<9).map { Hit(note: UInt8($0), velocity: 0, length: 0, offset: 3) }
        damaged.tracks[1].patch = 40
        damaged.tracks[1].octave = -3
        damaged.tracks[1].volume = 7
        damaged.tracks += Array(repeating: damaged.tracks[1], count: 5)

        let whole = try PlayPattern.decoded(from: damaged.encoded())
        #expect(whole.tempo == 200)
        #expect(whole.bars == whole.maxBars)
        #expect(whole.tonic == 11)
        #expect(whole.tracks.count == PlayPattern.maxTracks)
        #expect(whole.tracks.allSatisfy { $0.steps.count == whole.stepCount })
        // Nine hits on a step: the newest six that are drum pads stay (pad 8 is none).
        #expect(whole.tracks[0].steps[0].map(\.note) == [3, 4, 5, 6, 7])
        #expect(whole.tracks[0].steps[0].allSatisfy { $0.velocity == 1 && $0.length == 1 && $0.offset == 0 })
        #expect(whole.tracks[1].patch == SynthPatch.all.count - 1)
        #expect(whole.tracks[1].octave == PlayPattern.octaveRange.lowerBound)
        #expect(whole.tracks[1].volume == 1)
        // And the engine takes it.
        var engine = PlayEngine(pattern: whole)
        engine.apply(.setPlaying(true))
        #expect(engine.isPlaying)

        var none = busy
        none.tracks = []
        none.meter = Meter(beatsPerBar: 0, stepsPerBeat: 4)
        let fresh = none.validated()
        #expect(fresh.meter == .fourFour)
        #expect(fresh.tracks.count == 1)
        #expect(fresh.tracks[0].lens == .drums)
    }

    @Test func aPatternIsCalledByItsNameOrItsMeterAndTempo() {
        #expect(LoopName.patternTitle(name: nil, meter: "6/8", tempo: 131.6) == "6/8 at 132 BPM")
        #expect(LoopName.patternTitle(name: "Verse", meter: "4/4", tempo: 100) == "Verse")
    }
}
