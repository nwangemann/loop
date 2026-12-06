import Testing

@testable import LoopCore

@Suite struct PlayGridTests {
    private let straight = PlayPattern(tempo: 120).timing  // 6000 frames a step, 96 000 a loop

    @Test func onAStepIsThatStep() {
        for step in 0..<16 {
            #expect(PlayGrid.place(heardFrame: Double(step) * 6000, timing: straight) == step)
        }
    }

    @Test func aLittleEarlyOrLateIsStillTheStep() {
        #expect(PlayGrid.place(heardFrame: 24_000 - 2900, timing: straight) == 4)
        #expect(PlayGrid.place(heardFrame: 24_000 + 2900, timing: straight) == 4)
        #expect(PlayGrid.place(heardFrame: 24_000 + 3100, timing: straight) == 5)
        #expect(PlayGrid.place(heardFrame: 24_000 - 3100, timing: straight) == 3)
    }

    @Test func theEndOfTheLoopBelongsToItsStart() {
        #expect(PlayGrid.place(heardFrame: 95_000, timing: straight) == 0)
        #expect(PlayGrid.place(heardFrame: 92_000, timing: straight) == 15)
        #expect(PlayGrid.place(heardFrame: 500, timing: straight) == 0)
    }

    /// With swing, step 1 sounds at 6000 + 2400: a tap there is step 1, and the half-way points
    /// either side of it move too.
    @Test func swungStepsAreJudgedWhereTheySound() {
        let swung = PlayPattern(tempo: 120, swing: 0.4).timing
        #expect(PlayGrid.place(heardFrame: 8400, timing: swung) == 1)
        #expect(PlayGrid.place(heardFrame: 6000, timing: swung) == 1)
        #expect(PlayGrid.place(heardFrame: 4000, timing: swung) == 0)
        #expect(PlayGrid.place(heardFrame: 10_500, timing: swung) == 2)
        // The last step is swung late, so the seam's half-way point is later as well.
        #expect(PlayGrid.place(heardFrame: 93_000, timing: swung) == 15)
        #expect(PlayGrid.place(heardFrame: 94_500, timing: swung) == 0)
    }

    @Test func everyFrameOfAnAwkwardLoopLandsOnAStep() {
        let timing = PlayPattern(tempo: 93.7, meter: .sevenEight, bars: 2, swing: 0.3).timing
        for frame in stride(from: 0.0, to: Double(timing.loopFrames), by: 997) {
            let step = PlayGrid.place(heardFrame: frame, timing: timing)
            #expect((0..<timing.stepCount).contains(step))
            // No other step is nearer.
            let distance: (Int) -> Double = { other in
                let apart = abs(Double(timing.triggerFrame(other)) - frame)
                return min(apart, Double(timing.loopFrames) - apart)
            }
            #expect((0..<timing.stepCount).allSatisfy { distance(step) <= distance($0) })
        }
    }
}

@Suite struct PlayEditingTests {
    @Test func aLayerIsATextureByItsSound() {
        var pattern = PlayPattern().addingTrack()
        #expect(!pattern.isTexture(0) && !pattern.isTexture(1) && !pattern.isTexture(5))
        pattern = pattern.settingTrack(1) { $0.patch = 10 }
        #expect(pattern.isTexture(1))
        // The drums' kit 2 is not the synth's sound 2, nor would a kit 10 be a texture.
        pattern.tracks[0].patch = 10
        #expect(!pattern.isTexture(0))
    }

    private let empty = PlayPattern(tempo: 120)

    @Test func addingFollowsTheEnginesRule() {
        var pattern = empty
        for note in UInt8(0)..<8 { pattern = pattern.adding(Hit(note: note), track: 0, step: 1) }
        #expect(pattern.tracks[0].steps[1].map(\.note) == [2, 3, 4, 5, 6, 7])
        pattern = pattern.adding(Hit(note: 4, velocity: 9), track: 0, step: 1)
        #expect(pattern.tracks[0].steps[1].map(\.note) == [2, 3, 4, 5, 6, 7])
        #expect(pattern.tracks[0].steps[1][2].velocity == 9)

        var engine = PlayEngine(pattern: empty)
        for note in UInt8(0)..<8 { engine.apply(.addHit(track: 0, step: 1, hit: Hit(note: note), live: false)) }
        engine.apply(.addHit(track: 0, step: 1, hit: Hit(note: 4, velocity: 9), live: false))
        #expect(engine.hits(track: 0, step: 1) == pattern.tracks[0].steps[1])
    }

    @Test func editsLeaveTheOriginalAlone() {
        let changed = empty.adding(Hit(note: 0), track: 0, step: 0)
        #expect(empty.isEmpty)
        #expect(!changed.isEmpty)
    }

    @Test func editsOutsideThePatternChangeNothing() {
        #expect(empty.adding(Hit(note: 0), track: 3, step: 0) == empty)
        #expect(empty.adding(Hit(note: 0), track: 0, step: 16) == empty)
        #expect(empty.removing(note: 0, track: 0, step: -1) == empty)
        #expect(empty.clearing(track: 9) == empty)
        #expect(empty.clearing(track: 9, note: 0) == empty)
    }

    @Test func removingAndClearing() {
        var pattern = empty
        pattern.tracks.append(PlayPattern.Track(lens: .synth, stepCount: 16))
        pattern = pattern.adding(Hit(note: 0), track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 4)
            .adding(Hit(note: 60), track: 1, step: 4)
        #expect(pattern.removing(note: 0, track: 0, step: 0).tracks[0].steps[0] == [Hit(note: 2)])
        let noHats = pattern.clearing(track: 0, note: 2)
        #expect(noHats.tracks[0].hitCount == 1)
        #expect(noHats.tracks[1].hitCount == 1)
        let noDrums = pattern.clearing(track: 0)
        #expect(noDrums.tracks[0].hitCount == 0)
        #expect(noDrums.tracks[0].steps.count == 16)
        #expect(noDrums.tracks[1].hitCount == 1)
    }

    @Test func growingRepeatsAndShrinkingKeepsTheStart() {
        var pattern = empty
        pattern = pattern.adding(Hit(note: 0), track: 0, step: 0).adding(Hit(note: 1), track: 0, step: 12)
        let four = pattern.resized(bars: 4)
        #expect(four.bars == 4 && four.stepCount == 64)
        #expect(four.tracks[0].hitCount == 8)
        #expect(four.tracks[0].steps[48] == [Hit(note: 0)])
        #expect(four.tracks[0].steps[60] == [Hit(note: 1)])
        // Growing a three-bar pattern to four starts the repeat from the top.
        var three = four.resized(bars: 3)
        three = three.adding(Hit(note: 7), track: 0, step: 40)
        let again = three.resized(bars: 4)
        #expect(again.tracks[0].steps[48] == [Hit(note: 0)])
        #expect(again.tracks[0].steps[40] == [Hit(note: 7)])
        #expect(again.tracks[0].steps[56].isEmpty)

        let one = three.resized(bars: 1)
        #expect(one.tracks[0].steps.count == 16)
        #expect(one.tracks[0].hitCount == 2)
        #expect(pattern.resized(bars: 1) == pattern)
    }

    @Test func resizingKeepsWithinTheLimitAndCutsLongNotes() {
        let five = PlayPattern(meter: .fiveFour)
        #expect(five.maxBars == 12)
        #expect(five.resized(bars: 99).bars == 12)
        #expect(five.resized(bars: 0).bars == 1)

        var long = PlayPattern(tempo: 120, bars: 2)
        long.tracks.append(PlayPattern.Track(lens: .synth, stepCount: 32))
        long = long.adding(Hit(note: 60, length: 32), track: 1, step: 0)
        #expect(long.resized(bars: 1).tracks[1].steps[0][0].length == 16)
    }
}

@Suite struct PlaySetupTests {
    @Test func aNewMeterEmptiesTheLayersAndKeepsTheirSettings() {
        var pattern = PlayPattern(tempo: 90, bars: 4, swing: 0.2).adding(Hit(note: 0), track: 0, step: 3)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 3, octave: 2, volume: 0.5, stepCount: 64))
        pattern = pattern.adding(Hit(note: 40), track: 1, step: 60)
        let waltz = pattern.withMeter(.threeFour)
        #expect(waltz.meter == .threeFour && waltz.bars == 4 && waltz.tempo == 90 && waltz.swing == 0.2)
        #expect(waltz.isEmpty)
        #expect(waltz.tracks.map(\.steps.count) == [48, 48])
        #expect(waltz.tracks[1].lens == .synth && waltz.tracks[1].patch == 3 && waltz.tracks[1].octave == 2)
        #expect(waltz.tracks[1].volume == 0.5)
        #expect(pattern.withMeter(.fourFour) == pattern)
        // It needs a load, not commands.
        #expect(PlayPattern.commands(from: pattern, to: waltz) == nil)
    }

    @Test func tempoAndSwingAreHeldInRange() {
        let pattern = PlayPattern()
        #expect(pattern.withTempo(250).tempo == 200)
        #expect(pattern.withTempo(10).tempo == 60)
        #expect(pattern.withTempo(133).tempo == 133)
        #expect(pattern.withSwing(0.9).swing == 0.4)
        #expect(pattern.withSwing(-1).swing == 0)
        #expect(PlayPattern.commands(from: pattern, to: pattern.withTempo(133)) == [.setTempo(133)])
    }

    @Test func barChoicesFitTheMeter() {
        #expect(PlayPattern().barChoices == [1, 2, 4, 8])
        #expect(PlayPattern(meter: Meter(beatsPerBar: 9, stepsPerBeat: 6)).barChoices == [1, 2, 4])
    }
}

@Suite struct PlaySoundingTests {
    /// One bar at 120 (6000 frames a step): kick on steps 0 and 15, hat on step 4.
    private var pattern: PlayPattern {
        PlayPattern(tempo: 120)
            .adding(Hit(note: 0), track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 4)
            .adding(Hit(note: 0), track: 0, step: 15)
    }

    private func notes(at frame: Double, window: Double = 4800) -> [UInt8] {
        pattern.hitsSounding(track: 0, heardFrame: frame, window: window).map(\.note)
    }

    @Test func aHitShowsFromItsFrameForTheWindow() {
        #expect(notes(at: 23_999) == [])
        #expect(notes(at: 24_000) == [2])
        #expect(notes(at: 28_799) == [2])
        #expect(notes(at: 28_800) == [])
    }

    @Test func theLastStepStillShowsAcrossTheSeam() {
        // Step 15 is at 90 000; a window of 8000 runs 2000 frames into the next pass, where
        // step 0's kick shows as well.
        #expect(notes(at: 95_999, window: 8000) == [0])
        #expect(notes(at: 1000, window: 8000) == [0, 0])
        #expect(notes(at: 2500, window: 8000) == [0])
    }

    @Test func aWindowLongerThanAStepLooksFurtherBack() {
        #expect(notes(at: 24_000 + 13_000, window: 14_000) == [2])
    }

    @Test func swungHitsShowWhereTheySound() {
        let swung = PlayPattern(tempo: 120, swing: 0.4).adding(Hit(note: 1), track: 0, step: 1)
        #expect(swung.hitsSounding(track: 0, heardFrame: 6000, window: 2000).isEmpty)
        #expect(swung.hitsSounding(track: 0, heardFrame: 8400, window: 2000).map(\.note) == [1])
    }

    @Test func countsByNote() {
        #expect(pattern.hitCount(track: 0, note: 0) == 2)
        #expect(pattern.hitCount(track: 0, note: 2) == 1)
        #expect(pattern.hitCount(track: 0, note: 5) == 0)
        #expect(pattern.hitCount(track: 3, note: 0) == 0)
    }
}

@Suite struct PlayCommandsTests {
    /// A pattern of two layers with hits scattered by a seeded generator.
    private func scattered(seed: UInt32, fill: UInt32 = 3) -> PlayPattern {
        var seed = seed
        func next(_ below: UInt32) -> UInt32 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return (seed >> 16) % below
        }
        var pattern = PlayPattern(tempo: 120, bars: 2)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 2, stepCount: pattern.stepCount))
        for track in 0..<2 {
            for step in 0..<pattern.stepCount {
                for _ in 0..<next(fill) {
                    let note = track == 0 ? UInt8(next(8)) : UInt8(48 + next(24))
                    pattern = pattern.adding(
                        Hit(note: note, velocity: UInt8(40 + next(80)), length: UInt8(1 + next(3))), track: track, step: step)
                }
            }
        }
        return pattern
    }

    /// An engine loaded with `old` and given the commands holds exactly `new`.
    private func expectReached(from old: PlayPattern, to new: PlayPattern, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let commands = PlayPattern.commands(from: old, to: new) else {
            Issue.record("needs a load", sourceLocation: sourceLocation)
            return
        }
        var engine = PlayEngine(pattern: old)
        for command in commands { engine.apply(command) }
        for track in new.tracks.indices {
            for step in 0..<new.stepCount {
                #expect(
                    engine.hits(track: track, step: step) == new.tracks[track].steps[step],
                    "track \(track) step \(step)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func nothingChangedIsNoCommands() {
        let pattern = scattered(seed: 1)
        #expect(PlayPattern.commands(from: pattern, to: pattern) == [])
    }

    @Test func oneEditIsOneCommand() {
        let pattern = scattered(seed: 2)
        let added = pattern.adding(Hit(note: 99, velocity: 70), track: 1, step: 9)
        #expect(
            PlayPattern.commands(from: pattern, to: added)
                == [.addHit(track: 1, step: 9, hit: Hit(note: 99, velocity: 70), live: false)])
        #expect(PlayPattern.commands(from: added, to: pattern) == [.removeHit(track: 1, step: 9, note: 99)])
        #expect(PlayPattern.commands(from: pattern, to: pattern.clearing(track: 0)) == [.clearTrack(0)])
    }

    @Test func settingsBecomeTheirCommands() {
        let pattern = scattered(seed: 3)
        var changed = pattern
        changed.tempo = 90
        changed.swing = 0.2
        changed.tracks[1].muted = true
        changed.tracks[1].volume = 0.4
        #expect(
            PlayPattern.commands(from: pattern, to: changed) == [
                .setTempo(90), .setSwing(0.2),
                .setTrack(track: 1, patch: 2, octave: 4, volume: 0.4, pan: 0, muted: true),
            ])
    }

    @Test(arguments: [(UInt32(10), UInt32(11)), (20, 21), (30, 31), (40, 41)])
    func anyEditOfHitsIsReached(seeds: (UInt32, UInt32)) {
        // Sparse patterns keep within the command limit.
        let old = scattered(seed: seeds.0, fill: 2)
        let new = scattered(seed: seeds.1, fill: 2)
        expectReached(from: old, to: new)
        expectReached(from: new, to: old)
        expectReached(from: old, to: old.clearing(track: 0, note: 2))
        expectReached(from: old, to: old.clearing(track: 1))
    }

    /// The order of a step's hits is heard, so it is kept: here the open hat moves from before
    /// the closed hat to after it, which changes which one is cut.
    @Test func theOrderWithinAStepIsKept() {
        var old = PlayPattern(tempo: 120)
        old.tracks[0].steps[0] = [Hit(note: 3), Hit(note: 2), Hit(note: 0)]
        var new = old
        new.tracks[0].steps[0] = [Hit(note: 2), Hit(note: 0), Hit(note: 3)]
        expectReached(from: old, to: new)

        var patched = PlayEngine(pattern: old)
        for command in PlayPattern.commands(from: old, to: new)! { patched.apply(command) }
        patched.apply(.setPlaying(true))
        var loaded = PlayEngine(pattern: new)
        loaded.apply(.setPlaying(true))
        var original = PlayEngine(pattern: old)
        original.apply(.setPlaying(true))
        let want = render(&loaded, frames: 48_000).left
        #expect(render(&patched, frames: 48_000).left == want)
        #expect(render(&original, frames: 48_000).left != want)
    }

    @Test func aChangedHitIsReplacedInPlace() {
        var old = PlayPattern(tempo: 120)
        old.tracks[0].steps[3] = [Hit(note: 0), Hit(note: 1), Hit(note: 2)]
        var new = old
        new.tracks[0].steps[3][1].velocity = 30
        #expect(
            PlayPattern.commands(from: old, to: new)
                == [.addHit(track: 0, step: 3, hit: Hit(note: 1, velocity: 30), live: false)])
        expectReached(from: old, to: new)
    }

    @Test func structureNeedsALoad() {
        let pattern = scattered(seed: 5)
        #expect(PlayPattern.commands(from: pattern, to: pattern.resized(bars: 1)) == nil)
        var meter = pattern
        meter.meter = .threeFour
        #expect(PlayPattern.commands(from: pattern, to: meter) == nil)
        var patch = pattern
        patch.tracks[1].patch = 0
        #expect(PlayPattern.commands(from: pattern, to: patch) == nil)
        var lens = pattern
        lens.tracks[1].lens = .drums
        #expect(PlayPattern.commands(from: pattern, to: lens) == nil)
        var layers = pattern
        layers.tracks.removeLast()
        #expect(PlayPattern.commands(from: pattern, to: layers) == nil)
        #expect(PlayPattern.commands(from: layers, to: pattern) == nil)
    }

    @Test func tooManyChangesNeedALoad() {
        var old = PlayPattern(tempo: 120, bars: 8)
        var new = old
        for step in 0..<old.stepCount {
            old.tracks[0].steps[step] = [Hit(note: 0), Hit(note: 1)]
            new.tracks[0].steps[step] = [Hit(note: 2), Hit(note: 3)]
        }
        #expect(PlayPattern.commands(from: old, to: new) == nil)
    }
}

@Suite struct PlayLayerTests {
    @Test func layersAreAddedAsBassThenKeysThenLead() {
        var pattern = PlayPattern(bars: 2)
        let first = pattern
        pattern = pattern.addingTrack()
        #expect(pattern.tracks.count == 2)
        #expect(pattern.tracks[1].lens == .synth)
        #expect(pattern.trackName(1) == "Bass")
        #expect(pattern.tracks[1].octave == 2)
        #expect(pattern.tracks[1].steps.count == pattern.stepCount)
        // A new layer is a change of structure: the engine must load it.
        #expect(PlayPattern.commands(from: first, to: pattern) == nil)
        pattern = pattern.addingTrack().addingTrack()
        #expect((0..<4).map(pattern.trackName) == ["Drums", "Bass", "Keys", "Lead"])
        #expect(pattern.nextTrack == nil)
        #expect(pattern.addingTrack() == pattern)
    }

    @Test func aLayersSettingsAreHeldInRange() {
        let pattern = PlayPattern().addingTrack().adding(Hit(note: 40), track: 1, step: 3)
        let changed = pattern.settingTrack(1) {
            $0.octave = 9
            $0.volume = 3
            $0.patch = 99
            $0.muted = true
            $0.lens = .drums
            $0.steps = []
        }
        #expect(changed.tracks[1].octave == PlayPattern.octaveRange.upperBound)
        #expect(changed.tracks[1].volume == 1)
        #expect(changed.tracks[1].patch == SynthPatch.all.count - 1)
        #expect(changed.tracks[1].muted)
        #expect(changed.tracks[1].lens == .synth)
        #expect(changed.tracks[1].steps == pattern.tracks[1].steps)
        #expect(pattern.settingTrack(7) { $0.muted = true } == pattern)
    }

    @Test func muteAndVolumeGoAsCommandsAndAPatchAsALoad() {
        let pattern = PlayPattern().addingTrack()
        let muted = pattern.settingTrack(1) { $0.muted = true }
        #expect(PlayPattern.commands(from: pattern, to: muted)?.count == 1)
        let other = pattern.settingTrack(1) { $0.patch = 3 }
        #expect(PlayPattern.commands(from: pattern, to: other) == nil)
    }

    @Test func aKeyChangeMovesNoNotesAndNeedsNoCommands() {
        let pattern = PlayPattern().addingTrack().adding(Hit(note: 40), track: 1, step: 0)
        let moved = pattern.withKey(tonic: 15, mode: "minor")
        #expect(moved.tonic == 3)
        #expect(moved.mode == "minor")
        #expect(moved.tracks == pattern.tracks)
        #expect(PlayPattern.commands(from: pattern, to: moved) == [])
    }
}

@Suite struct PlayScaleTests {
    @Test func padsClimbTheScaleFromTheTonic() async throws {
        let analyzer = try LoopAnalyzer()
        let major = try await analyzer.scale(tonic: 0, mode: "major")
        #expect(major.intervals == [0, 2, 4, 5, 7, 9, 11])
        #expect((0..<8).map { major.note(pad: $0, tonic: 0, octave: 4) } == [60, 62, 64, 65, 67, 69, 71, 72])
        #expect((0..<8).map { major.name(pad: $0, tonic: 0, octave: 4) } == ["C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5"])

        // A minor from A2; the names turn over at C, as octave numbers do.
        let minor = try await analyzer.scale(tonic: 9, mode: "minor")
        #expect((0..<8).map { minor.note(pad: $0, tonic: 9, octave: 2) } == [45, 47, 48, 50, 52, 53, 55, 57])
        #expect((0..<3).map { minor.name(pad: $0, tonic: 9, octave: 2) } == ["A2", "B2", "C3"])

        // Flat keys are spelled with flats.
        let flat = try await analyzer.scale(tonic: 5, mode: "major")
        #expect(flat.names[3] == "Bb")
    }

    /// Twelve tonics in each of seven modes and two pentatonics, and each is the scale that
    /// asking for it alone gives.
    @Test func everyPadKeyIsListedWithItsScale() async throws {
        let analyzer = try LoopAnalyzer()
        let keys = try await analyzer.padKeys()
        #expect(keys.count == 108)
        #expect(Set(keys.map(\.id)).count == 108)
        #expect(keys.prefix(13).map(\.name) == [
            "C major", "Db major", "D major", "Eb major", "E major", "F major", "Gb major", "G major", "Ab major",
            "A major", "Bb major", "B major", "C dorian",
        ])
        for key in keys where key.tonic % 5 == 0 {
            #expect(try await analyzer.scale(tonic: key.tonic, mode: key.mode) == key.scale)
        }
    }

    /// A mode is spelled as the major key with its notes: C mixolydian has F major's Bb, and
    /// C lydian has G major's F#.
    @Test func modesAreSpelledByTheirNotes() async throws {
        let keys = try await LoopAnalyzer().padKeys()
        let scale: (String) -> PadKey? = { name in keys.first { $0.name == name } }
        #expect(scale("C mixolydian")?.names == ["C", "D", "E", "F", "G", "A", "Bb"])
        #expect(scale("C lydian")?.names == ["C", "D", "E", "F#", "G", "A", "B"])
        #expect(scale("D dorian")?.intervals == [0, 2, 3, 5, 7, 9, 10])
        #expect(scale("Eb dorian")?.names.first == "Eb")
    }

    /// Five notes to the octave: the sixth pad is the tonic again, and eight pads reach the
    /// third above it.
    @Test func aPentatonicTurnsOverAfterFivePads() async throws {
        let keys = try await LoopAnalyzer().padKeys()
        let minor = try #require(keys.first { $0.name == "A minor pentatonic" }).scale
        #expect(minor.names == ["A", "C", "D", "E", "G"])
        #expect((0..<8).map { minor.note(pad: $0, tonic: 9, octave: 3) } == [57, 60, 62, 64, 67, 69, 72, 74])
        #expect((0..<8).map { minor.name(pad: $0, tonic: 9, octave: 3) } == ["A3", "C4", "D4", "E4", "G4", "A4", "C5", "D5"])
        let major = try #require(keys.first { $0.name == "C major pentatonic" }).scale
        #expect(major.intervals == [0, 2, 4, 7, 9])
    }

    @Test func notesStayInsideMIDI() {
        let scale = PlayScale(intervals: [0, 2, 4, 5, 7, 9, 11], names: ["C", "D", "E", "F", "G", "A", "B"])
        #expect(scale.note(pad: 7, tonic: 11, octave: 12) == 127)
        #expect(scale.note(pad: 0, tonic: 0, octave: -5) == 0)
        #expect(PlayScale(intervals: [], names: []).name(pad: 0, tonic: 0, octave: 4) == "")
    }
}
