import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayTransposeTests {
    /// Keys: one oscillator on the note, a short release.
    private func pattern(note: UInt8, transpose: Int? = nil) -> PlayPattern {
        var pattern = PlayPattern(tempo: 120)
        var track = PlayPattern.Track(lens: .synth, patch: 4, stepCount: pattern.stepCount)
        track.steps[0] = [Hit(note: note, length: 4)]
        track.transpose = transpose
        pattern.tracks.append(track)
        return pattern
    }

    private func played(_ engine: inout PlayEngine, frames: Int = 48_000) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in engine.render(left: left, right: right) }
        }
        return left
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    /// A C moved up seven semitones is, sample for sample, a G.
    @Test func aTransposedLayerSoundsTheNotesThatFarAway() {
        var moved = playing(pattern(note: 60, transpose: 7))
        var written = playing(pattern(note: 67))
        var plain = playing(pattern(note: 60))
        let heard = played(&moved)
        #expect(heard == played(&written))
        #expect(heard != played(&plain))
        var down = playing(pattern(note: 60, transpose: -12))
        var low = playing(pattern(note: 48))
        #expect(played(&down) == played(&low))
    }

    /// Changed while the loop plays, it is heard from the next note and needs no load.
    @Test func theCommandDoesWhatALoadDoes() throws {
        let before = pattern(note: 60)
        let after = before.settingTrack(1) { $0.transpose = 5 }
        let commands = try #require(PlayPattern.commands(from: before, to: after))
        #expect(commands == [.setTranspose(track: 1, semitones: 5)])
        var engine = PlayEngine(pattern: before)
        for command in commands { engine.apply(command) }
        #expect(engine.transpose(track: 1) == 5)
        engine.apply(.setPlaying(true))
        var loaded = playing(after)
        #expect(played(&engine) == played(&loaded))
        // And back to none.
        #expect(PlayPattern.commands(from: after, to: before) == [.setTranspose(track: 1, semitones: 0)])
    }

    /// A note held by hand is let go by its `noteOff` though the layer is transposed, and one
    /// held across a change of transposition is let go by the change: neither is left ringing.
    @Test func heldNotesAreNotLeftRinging() {
        var empty = pattern(note: 60, transpose: 3)
        empty.tracks[1].steps[0] = []
        var engine = PlayEngine(pattern: empty)
        engine.apply(.noteOn(track: 1, note: 60, velocity: 100))
        #expect(played(&engine, frames: 24_000).contains { abs($0) > 0.01 })
        engine.apply(.noteOff(track: 1, note: 60))
        _ = played(&engine, frames: 144_000)
        #expect(played(&engine, frames: 4800).allSatisfy { $0 == 0 })

        engine.apply(.noteOn(track: 1, note: 60, velocity: 100))
        _ = played(&engine, frames: 4800)
        engine.apply(.setTranspose(track: 1, semitones: -2))
        engine.apply(.noteOff(track: 1, note: 60))
        _ = played(&engine, frames: 144_000)
        #expect(played(&engine, frames: 4800).allSatisfy { $0 == 0 })
    }

    /// Notes moved past the ends of MIDI's range stop at the end.
    @Test func aTransposedNoteStaysInsideMIDI() {
        var top = playing(pattern(note: 125, transpose: 12))
        var highest = playing(pattern(note: 127))
        #expect(played(&top) == played(&highest))
    }

    @Test func itIsHeldToItsRangeAndTheDrumsHaveNone() {
        let pattern = pattern(note: 60)
        #expect(pattern.settingTrack(1) { $0.transpose = 40 }.tracks[1].transpose == 12)
        #expect(pattern.settingTrack(1) { $0.transpose = -40 }.tracks[1].transpose == -12)
        #expect(pattern.settingTrack(1) { $0.transpose = 0 }.tracks[1].transpose == nil)
        #expect(pattern.settingTrack(0) { $0.transpose = 5 }.tracks[0].transpose == nil)
    }

    /// No transposition writes no key, a pattern saved before it reads as it sounded, and a
    /// damaged value is put right.
    @Test func itIsSavedAndAVersionFivePatternIsRead() throws {
        let plain = pattern(note: 60)
        #expect(!String(decoding: try plain.encoded(), as: UTF8.self).contains("transpose"))
        let moved = plain.settingTrack(1) { $0.transpose = -3 }
        #expect(try PlayPattern.decoded(from: moved.encoded()) == moved)

        func json(version: Int, drums: String, synth: String) -> Data {
            Data(
                """
                {"version":\(version),"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
                "mode":"major","tracks":[{"lens":"drums","patch":0,"octave":4,"volume":0.8,"pan":0,"muted":false\(drums),\
                "steps":[[],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]},\
                {"lens":"synth","patch":4,"octave":4,"volume":0.8,"pan":0,"muted":false\(synth),\
                "steps":[[{"note":60,"velocity":100,"length":4,"offset":0}],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]}]}
                """.utf8)
        }
        let old = try PlayPattern.decoded(from: json(version: 5, drums: "", synth: ""))
        #expect(old == plain)
        #expect(old.version == PlayPattern.currentVersion)
        let damaged = try PlayPattern.decoded(from: json(version: 6, drums: #","transpose":4"#, synth: #","transpose":99"#))
        #expect(damaged.tracks[0].transpose == nil)
        #expect(damaged.tracks[1].transpose == 12)
    }
}
