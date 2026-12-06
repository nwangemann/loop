import Foundation
import Testing

@testable import LoopCore

private func render(_ voice: inout SynthVoice, frames: Int, block: Int = 512) -> [Float] {
    var out = [Float](repeating: 0, count: frames)
    out.withUnsafeMutableBufferPointer { buffer in
        var done = 0
        while done < frames {
            let count = min(block, frames - done)
            voice.render(into: UnsafeMutableBufferPointer(rebasing: buffer[done..<done + count]))
            done += count
        }
    }
    return out
}

/// The frequency of the strongest bin in one Hann frame of 16 384 samples (2.9 Hz a bin).
private func peakHertz(_ samples: [Float], from start: Int = 0) -> Double {
    let size = 16_384
    let magnitudes = Spectrum(size: size).magnitudes(of: samples.map(Double.init), from: start)
    let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] }!
    return Double(peak) * PlayTiming.sampleRate / Double(size)
}

@Suite struct SynthVoiceTests {
    static let patches = Array(SynthPatch.all.indices)

    private func voice(_ patch: Int) -> SynthVoice { SynthVoice(patch: SynthPatch.all[patch]) }

    /// A saved pattern keeps its patch by its place in the list, so the list only grows at its end.
    @Test func patchesAreNamedAndSane() {
        #expect(SynthPatch.all.map(\.name) == ["Pluck", "Bass", "Lead", "Pad", "Keys", "Sub", "Organ", "Strings", "E-piano", "Bell", "Wind", "Drone"])
        #expect(SynthPatch.all.filter(\.isTexture).map(\.name) == ["Wind", "Drone"])
        for patch in SynthPatch.all {
            #expect(patch.level > 0 && patch.level <= 1)
            #expect(patch.sustain >= 0 && patch.sustain <= 1)
        }
    }

    @Test(arguments: patches) func silentUntilPlayed(patch: Int) {
        var voice = voice(patch)
        #expect(render(&voice, frames: 1000).allSatisfy { $0 == 0 })
    }

    /// The A above middle C sounds at 440 Hz, whatever the patch adds around it. (Noise has no
    /// note: `theWindHasNoPitch`.)
    @Test(arguments: patches.filter { SynthPatch.all[$0].wave != .noise }) func aIs440(patch: Int) {
        var voice = voice(patch)
        voice.trigger(note: 69, velocity: 127)
        #expect(abs(peakHertz(render(&voice, frames: 20_000)) - 440) <= 3)
    }

    @Test(arguments: [(57, 220.0), (81, 880.0), (60, 261.63), (36, 65.41)])
    func notesAreInTune(note: UInt8, hertz: Double) {
        // Keys: one oscillator on the note, so nothing beats.
        var voice = voice(4)
        voice.trigger(note: note, velocity: 127)
        #expect(abs(peakHertz(render(&voice, frames: 20_000)) - hertz) <= 3)
    }

    /// A sequenced note lets go when its gate is up and is silent six releases later.
    @Test(arguments: patches) func aGatedNoteLetsGoAndStops(patch: Int) {
        var voice = voice(patch)
        let gate = 12_000
        voice.trigger(note: 60, velocity: 127, gateFrames: gate)
        #expect(!voice.isHeld)
        // An envelope is under the floor (0.0005) after 7.6 of its time constants.
        let tail = Int(8 * SynthPatch.all[patch].release * PlayTiming.sampleRate)
        let out = render(&voice, frames: gate + tail + 1000)
        #expect(out[..<gate].contains { abs($0) > 0.01 } || SynthPatch.all[patch].attack > 0.1)
        #expect(out[(gate + tail)...].allSatisfy { $0 == 0 })
        #expect(!voice.isSounding)
        let late = gate + Int(6 * SynthPatch.all[patch].release * PlayTiming.sampleRate)
        #expect(out[late...].allSatisfy { abs($0) < 0.002 })
    }

    /// A held note sounds until it is released, unless the patch itself dies away.
    @Test func aHeldNoteLastsUntilReleased() {
        var lead = voice(2)
        lead.trigger(note: 60, velocity: 127)
        #expect(lead.isHeld)
        let held = render(&lead, frames: 96_000)
        #expect(held[90_000...].contains { abs($0) > 0.05 })
        lead.release()
        #expect(!lead.isHeld)
        _ = render(&lead, frames: Int(8 * 0.2 * 48_000))
        #expect(!lead.isSounding)
    }

    @Test func thePluckDiesAwayUnderAHeldFinger() {
        var pluck = voice(0)
        pluck.trigger(note: 60, velocity: 127)
        _ = render(&pluck, frames: Int(8 * 0.25 * 48_000) + 200)
        #expect(!pluck.isSounding)
    }

    /// The pad swells; the pluck is at full level within a few milliseconds.
    @Test func attacksDiffer() {
        let peak: ([Float]) -> Float = { $0.map(abs).max() ?? 0 }
        var pad = voice(3)
        pad.trigger(note: 60, velocity: 127)
        let swell = render(&pad, frames: 48_000)
        #expect(peak(Array(swell[..<2400])) < 0.3 * peak(Array(swell[24_000...])))
        var pluck = voice(0)
        pluck.trigger(note: 60, velocity: 127)
        let hit = render(&pluck, frames: 48_000)
        #expect(peak(Array(hit[..<960])) > 0.5 * peak(hit))
    }

    /// The same note gives the same samples whatever sounded before and whatever the block.
    @Test(arguments: patches) func aNoteIsAlwaysTheSame(patch: Int) {
        var first = voice(patch)
        first.trigger(note: 64, velocity: 100, gateFrames: 5000)
        let once = render(&first, frames: 20_000, block: 512)

        var second = voice(patch)
        second.trigger(note: 40, velocity: 30)
        _ = render(&second, frames: 777, block: 64)
        second.trigger(note: 64, velocity: 100, gateFrames: 5000)
        #expect(render(&second, frames: 20_000, block: 4099) == once)
    }

    @Test(arguments: patches) func staysFiniteAndModest(patch: Int) {
        var voice = voice(patch)
        voice.trigger(note: 96, velocity: 127)
        let high = render(&voice, frames: 24_000)
        voice.trigger(note: 24, velocity: 127)
        let low = render(&voice, frames: 24_000)
        #expect((high + low).allSatisfy { $0.isFinite && abs($0) <= 1 })
    }

    /// Noise is the same whatever the note, and spread over the spectrum, not gathered at one
    /// frequency.
    @Test func theWindHasNoPitch() {
        var low = voice(10)
        low.trigger(note: 40, velocity: 100)
        var high = voice(10)
        high.trigger(note: 80, velocity: 100)
        let out = render(&low, frames: 48_000)
        #expect(out == render(&high, frames: 48_000))
        let energy = Spectrum(size: 16_384).magnitudes(of: out.map(Double.init), from: 24_000).map { $0 * $0 }
        #expect((energy.max() ?? 0) < 0.1 * energy.reduce(0, +))
    }

    /// A texture swells and lingers: it is quiet in its first 50 ms and still sounds half a
    /// second after it is let go.
    @Test(arguments: [10, 11]) func aTextureSwellsAndLingers(patch: Int) {
        let peak: (ArraySlice<Float>) -> Float = { $0.map(abs).max() ?? 0 }
        var voice = voice(patch)
        voice.trigger(note: 48, velocity: 127, gateFrames: 96_000)
        let out = render(&voice, frames: 144_000)
        let full = peak(out[72_000..<96_000])
        #expect(peak(out[..<2400]) < 0.3 * full)
        #expect(peak(out[120_000..<122_400]) > 0.2 * full)
    }

    /// An FM note starts bright and mellows: the modulator's sidebands fall away and leave the
    /// note itself.
    @Test(arguments: [8, 9]) func anFMNoteMellows(patch: Int) {
        var voice = voice(patch)
        voice.trigger(note: 57, velocity: 127)
        let out = render(&voice, frames: 48_000).map(Double.init)
        let spectrum = Spectrum(size: 4096)
        let bin = PlayTiming.sampleRate / 4096
        // The share of the energy that is not within 40 Hz of the note (220 Hz).
        let others: (Int) -> Double = { start in
            let energy = spectrum.magnitudes(of: out, from: start).map { $0 * $0 }
            let near = energy.enumerated().filter { abs(Double($0.offset) * bin - 220) < 40 }.reduce(0) { $0 + $1.element }
            return 1 - near / energy.reduce(0, +)
        }
        #expect(others(0) > 0.2)
        #expect(others(40_000) < 0.5 * others(0))
    }

    /// The bell's modulator is not a harmonic of the note, so neither are its overtones.
    @Test func theBellIsInharmonic() {
        var bell = voice(9)
        bell.trigger(note: 57, velocity: 127)
        let out = render(&bell, frames: 8192).map(Double.init)
        let magnitudes = Spectrum(size: 8192).magnitudes(of: out, from: 0)
        let bin = PlayTiming.sampleRate / 8192
        let level: (Double) -> Double = { hertz in
            let centre = Int((hertz / bin).rounded())
            return magnitudes[centre - 2...centre + 2].max() ?? 0
        }
        // 220 + 3.5 × 220 = 990 Hz is there; the harmonic beside it, 880 Hz, is not.
        #expect(level(990) > 10 * level(880))
        #expect(level(990) > 0.2 * level(220))
    }

    /// A soft FM note is duller as well as quieter: less of it is overtones.
    @Test func aSoftFMNoteIsDuller() {
        let overtones: (UInt8) -> Double = { velocity in
            var voice = SynthVoice(patch: SynthPatch.all[8])
            voice.trigger(note: 57, velocity: velocity)
            let out = render(&voice, frames: 4096).map(Double.init)
            let energy = Spectrum(size: 4096).magnitudes(of: out, from: 0).map { $0 * $0 }
            let bin = PlayTiming.sampleRate / 4096
            let high = energy.enumerated().filter { Double($0.offset) * bin > 330 }.reduce(0) { $0 + $1.element }
            return high / energy.reduce(0, +)
        }
        #expect(overtones(30) < 0.6 * overtones(127))
    }

    /// The index is held down for a high note, so nothing folds back under the note. Without
    /// the hold, the third sideband of a C8 from the bell (4186 + 3 × 14 651 Hz) comes back
    /// from the sample rate at 139 Hz. An arpeggio over three octaves reaches that high.
    @Test func aHighFMNoteDoesNotAlias() {
        var bell = voice(9)
        bell.trigger(note: 108, velocity: 127)
        let out = render(&bell, frames: 8192).map(Double.init)
        let magnitudes = Spectrum(size: 8192).magnitudes(of: out, from: 0)
        let bin = PlayTiming.sampleRate / 8192
        let peak = magnitudes.max() ?? 0
        let below = magnitudes.enumerated().filter { Double($0.offset) * bin < 1800 }.map(\.element).max() ?? 0
        #expect(below < 0.02 * peak)
    }

    /// A saw's jump is smoothed: a high note has far less energy between its harmonics than
    /// the same wave drawn naively.
    @Test func highNotesDoNotAlias() {
        var lead = SynthVoice(patch: SynthPatch(name: "Saw", wave: .saw, cutoff: 20_000, sustain: 1))
        lead.trigger(note: 108, velocity: 127)  // 4186 Hz
        let out = render(&lead, frames: 20_000)
        let size = 16_384
        let magnitudes = Spectrum(size: size).magnitudes(of: out.map(Double.init), from: 2000)
        let bin = PlayTiming.sampleRate / Double(size)
        let fundamental = 4186.01
        var harmonic = 0.0
        var between = 0.0
        for (index, magnitude) in magnitudes.enumerated() where Double(index) * bin > 200 {
            let ratio = Double(index) * bin / fundamental
            if abs(ratio - ratio.rounded()) < 0.02 { harmonic += magnitude * magnitude } else { between += magnitude * magnitude }
        }
        #expect(between < 0.01 * harmonic)
    }

    @Test func chokingFadesQuickly() {
        var pad = voice(3)
        pad.trigger(note: 60, velocity: 127)
        _ = render(&pad, frames: 48_000)
        pad.choke()
        #expect(render(&pad, frames: 4000)[960...].allSatisfy { $0 == 0 })
        #expect(!pad.isSounding)
    }
}

@Suite struct PlayEngineSynthTests {
    /// A drum layer and a Lead layer, one bar at 120.
    private func pattern(patch: Int = 2) -> PlayPattern {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: patch, stepCount: pattern.stepCount))
        return pattern
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    @Test func aSequencedNoteStartsOnItsFrameAndLastsItsLength() {
        var pattern = pattern()
        pattern.tracks[1].steps[4] = [Hit(note: 69, velocity: 127, length: 2)]
        var engine = playing(pattern)
        let out = render(&engine, frames: 120_000).left
        // A smoothed saw starts from zero, so its first sound is the frame after its step's.
        #expect(out[...24_000].allSatisfy { $0 == 0 })
        #expect(out[24_001] != 0)
        // Held for 1.9 steps (11 400 frames), then the Lead's 0.2 s release, and silent until
        // the step comes round again at 120 000.
        #expect(out[34_000..<35_400].contains { abs($0) > 0.05 })
        let silentFrom = 24_000 + 11_400 + Int(8 * 0.2 * 48_000)
        #expect(silentFrom < 120_000)
        #expect(out[silentFrom...].allSatisfy { $0 == 0 })
        #expect(abs(peakHertz(Array(out[24_000...])) - 440) <= 3)
    }

    @Test func aHeldNoteSoundsUntilNoteOff() {
        var engine = PlayEngine(pattern: pattern())
        engine.apply(.noteOn(track: 1, note: 60, velocity: 100))
        #expect(render(&engine, frames: 48_000).left[40_000...].contains { abs($0) > 0.02 })
        // A note off for another note, or for the drum layer, changes nothing.
        engine.apply(.noteOff(track: 1, note: 61))
        engine.apply(.noteOff(track: 0, note: 60))
        #expect(render(&engine, frames: 48_000).left[40_000...].contains { abs($0) > 0.02 })
        engine.apply(.noteOff(track: 1, note: 60))
        #expect(render(&engine, frames: 96_000).left[80_000...].allSatisfy { $0 == 0 })
    }

    /// Six voices: a seventh note takes the place of the one that started first.
    @Test func theSeventhNoteStealsTheOldest() {
        var seven = PlayEngine(pattern: pattern())
        for note in UInt8(60)..<67 {
            seven.apply(.noteOn(track: 1, note: note, velocity: 100))
            _ = render(&seven, frames: 480)
        }
        // The same without the first note: once it is stolen the two sound alike, apart from
        // the stolen voice having started 480 frames later in the other engine.
        seven.apply(.noteOff(track: 1, note: 60))
        let before = render(&seven, frames: 4800).left
        // Note 60 is gone: letting go of the other six leaves silence.
        for note in UInt8(61)..<67 { seven.apply(.noteOff(track: 1, note: note)) }
        let after = render(&seven, frames: 96_000).left
        #expect(before.contains { abs($0) > 0.05 })
        #expect(after[80_000...].allSatisfy { $0 == 0 })

        // With only six, the first is still there after the others are let go.
        var six = PlayEngine(pattern: pattern())
        for note in UInt8(60)..<66 { six.apply(.noteOn(track: 1, note: note, velocity: 100)) }
        for note in UInt8(61)..<66 { six.apply(.noteOff(track: 1, note: note)) }
        #expect(render(&six, frames: 96_000).left[80_000...].contains { abs($0) > 0.02 })
    }

    /// Playing a note that is already sounding restarts its voice and takes no second one.
    @Test func theSameNoteReusesItsVoice() {
        var engine = PlayEngine(pattern: pattern())
        for _ in 0..<10 {
            engine.apply(.noteOn(track: 1, note: 60, velocity: 100))
            _ = render(&engine, frames: 480)
        }
        for note in UInt8(61)..<66 { engine.apply(.noteOn(track: 1, note: note, velocity: 100)) }
        // All six voices are in use and none was stolen: every note is still let go by name.
        for note in UInt8(60)..<66 { engine.apply(.noteOff(track: 1, note: note)) }
        #expect(render(&engine, frames: 96_000).left[80_000...].allSatisfy { $0 == 0 })
    }

    @Test func sixHeldNotesOnEveryLayerStayWithinRange() {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks = (0..<4).map { PlayPattern.Track(lens: .synth, patch: $0 + 1, volume: 1, stepCount: 16) }
        var engine = PlayEngine(pattern: pattern)
        for track in UInt8(0)..<4 {
            for note in [48, 52, 55, 60, 64, 67] as [UInt8] {
                engine.apply(.noteOn(track: track, note: note, velocity: 127))
            }
        }
        let out = render(&engine, frames: 96_000)
        #expect(out.left.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect(out.left.contains { abs($0) > 0.9 })
    }

    @Test func theLoopRepeatsExactlyWithSynths() {
        var pattern = pattern(patch: 0)
        pattern.tracks[0].steps[0] = [Hit(note: 0)]
        for (step, note) in [(0, 60), (3, 63), (6, 67), (8, 60), (11, 63), (14, 70)] {
            pattern.tracks[1].steps[step] = [Hit(note: UInt8(note), length: 2), Hit(note: UInt8(note + 12))]
        }
        var engine = playing(pattern)
        _ = render(&engine, frames: 96_000)
        let second = render(&engine, frames: 96_000, block: 480)
        let third = render(&engine, frames: 96_000, block: 333)
        #expect(second.left == third.left)
    }

    @Test func aMutedSynthLayerIsSilent() {
        var pattern = pattern()
        pattern.tracks[1].steps[0] = [Hit(note: 60, length: 4)]
        pattern.tracks[1].muted = true
        var engine = playing(pattern)
        #expect(render(&engine, frames: 96_000).left.allSatisfy { $0 == 0 })
    }

    @Test func allNotesOffSilencesHeldNotes() {
        var engine = PlayEngine(pattern: pattern(patch: 3))
        engine.apply(.noteOn(track: 1, note: 60, velocity: 127))
        _ = render(&engine, frames: 48_000)
        engine.apply(.allNotesOff)
        #expect(render(&engine, frames: 4000).left[960...].allSatisfy { $0 == 0 })
    }

    /// A new patch arrives with a load and is heard on the next note.
    @Test func loadingChangesThePatch() {
        var pluck = pattern(patch: 0)
        pluck.tracks[1].steps[0] = [Hit(note: 60, length: 8)]
        var pad = pluck
        pad.tracks[1].patch = 3
        var engine = playing(pluck)
        let first = render(&engine, frames: 96_000).left
        engine.load(pad)
        let second = render(&engine, frames: 96_000).left
        var reference = playing(pad)
        #expect(second == render(&reference, frames: 96_000).left)
        #expect(first != second)
    }

    /// A new kit arrives with a load, like a patch, and the same pads then sound different.
    @Test func loadingChangesTheKit() {
        var classic = PlayPattern(tempo: 120)
        classic.tracks[0].steps[0] = [Hit(note: 0), Hit(note: 1)]
        var deep = classic
        deep.tracks[0].patch = 2
        var engine = playing(classic)
        let first = render(&engine, frames: 96_000).left
        engine.load(deep)
        let second = render(&engine, frames: 96_000).left
        var reference = playing(deep)
        #expect(second == render(&reference, frames: 96_000).left)
        #expect(first != second)
    }

    private func peakHertz(_ samples: [Float]) -> Double {
        let size = 16_384
        let magnitudes = Spectrum(size: size).magnitudes(of: samples.map(Double.init), from: 0)
        let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] }!
        return Double(peak) * PlayTiming.sampleRate / Double(size)
    }
}
