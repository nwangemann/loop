import Testing

@testable import LoopCore

@Suite struct ArpTests {
    /// C, E and G held, pressed in the order E, C, G.
    private var chord: ArpHeld {
        var held = ArpHeld()
        held.press(note: 64, velocity: 90)
        held.press(note: 60, velocity: 100)
        held.press(note: 67, velocity: 110)
        return held
    }

    private func notes(_ held: ArpHeld, _ mode: Arp.Mode, octaves: Int = 1, turns: Int) -> [UInt8] {
        (0..<turns).compactMap { Arp.next(held, tick: $0, mode: mode, octaves: octaves)?.note }
    }

    @Test func upClimbsByPitchAndThroughTheOctaves() {
        #expect(notes(chord, .up, turns: 4) == [60, 64, 67, 60])
        #expect(notes(chord, .up, octaves: 2, turns: 7) == [60, 64, 67, 72, 76, 79, 60])
    }

    @Test func downStartsAtTheTop() {
        #expect(notes(chord, .down, octaves: 2, turns: 7) == [79, 76, 72, 67, 64, 60, 79])
    }

    @Test func upAndDownSoundsNeitherEndTwice() {
        #expect(notes(chord, .upDown, turns: 9) == [60, 64, 67, 64, 60, 64, 67, 64, 60])
    }

    @Test func asPlayedKeepsTheOrderOfTheFingers() {
        #expect(notes(chord, .asPlayed, octaves: 2, turns: 7) == [64, 60, 67, 76, 72, 79, 64])
    }

    @Test func randomIsTheSameEveryTimeAndStaysInTheChord() {
        let first = notes(chord, .random, octaves: 2, turns: 64)
        #expect(first == notes(chord, .random, octaves: 2, turns: 64))
        #expect(Set(first).isSubset(of: [60, 64, 67, 72, 76, 79]))
        // It moves about: more than two different notes in sixty-four turns.
        #expect(Set(first).count > 2)
    }

    @Test func aNoteCarriesItsOwnVelocity() {
        #expect(Arp.next(chord, tick: 1, mode: .up, octaves: 1)?.velocity == 90)
        #expect(Arp.next(chord, tick: 0, mode: .asPlayed, octaves: 1)?.velocity == 90)
    }

    @Test func oneNoteRepeatsAndNothingHeldIsSilent() {
        var one = ArpHeld()
        one.press(note: 48, velocity: 100)
        for mode in Arp.Mode.allCases {
            #expect(notes(one, mode, turns: 3) == [48, 48, 48])
            #expect(Arp.next(ArpHeld(), tick: 0, mode: mode, octaves: 3) == nil)
        }
    }

    @Test func theTopOfTheRangeFoldsDownAnOctave() {
        var high = ArpHeld()
        high.press(note: 120, velocity: 100)
        #expect(notes(high, .up, octaves: 3, turns: 3) == [120, 120, 120])
    }

    @Test func settingsAreHeldToTheirRanges() {
        #expect(Arp(rate: 0).rate == 1)
        #expect(Arp(octaves: 9).octaves == 3)
        #expect(Arp(octaves: 0).octaves == 1)
    }
}

@Suite struct ArpHeldTests {
    private func notes(_ held: ArpHeld) -> [UInt8] { (0..<held.count).map { held.note($0) } }

    @Test func aNoteThatHasSoundedLeavesWhenLetGo() {
        var held = ArpHeld()
        held.press(note: 60, velocity: 100)
        held.press(note: 64, velocity: 100)
        held.sounded()
        held.release(note: 60)
        #expect(notes(held) == [64])
    }

    @Test func aNoteLetGoBeforeItSoundedStaysForOneTurn() {
        var held = ArpHeld()
        held.press(note: 60, velocity: 100)
        held.release(note: 60)
        #expect(notes(held) == [60])
        held.sounded()
        #expect(held.count == 0)
    }

    @Test func pressingAHeldNoteAgainKeepsItsPlaceAndKeepsIt() {
        var held = ArpHeld()
        held.press(note: 60, velocity: 100)
        held.press(note: 64, velocity: 100)
        held.release(note: 60)
        held.press(note: 60, velocity: 80)
        held.sounded()
        #expect(notes(held) == [60, 64])
        #expect(held.velocity(0) == 80)
    }

    @Test func aNinthNotePushesOutTheFirst() {
        var held = ArpHeld()
        for note in UInt8(60)..<69 { held.press(note: note, velocity: note) }
        #expect(notes(held) == Array(61...68))
        #expect((0..<8).map { held.velocity($0) } == Array(61...68))
    }

    @Test func rankingByPitchFindsEachNote() {
        var held = ArpHeld()
        for note: UInt8 in [67, 60, 72, 64] { held.press(note: note, velocity: 100) }
        #expect((0..<4).map { held.note(held.indexByPitch($0)) } == [60, 64, 67, 72])
    }
}

@Suite struct PlayRepeatTests {
    private static let hat: UInt8 = 2

    /// A bar of 4/4 at 120 (6000 frames a step) with a drum layer and a Keys layer, playing.
    private func engine(_ arp: Arp, track: UInt8 = 0) -> PlayEngine {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, stepCount: pattern.stepCount))
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setArp(track: track, arp: arp))
        return engine
    }

    @Test func aHeldDrumPadRepeatsOnTheRate() {
        var engine = engine(Arp(isOn: true, rate: 4))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.setPlaying(true))
        let out = render(&engine, frames: 96_000)
        // The hat starts from a click, so its first sample is on the step's own frame.
        #expect(onsets(out.left) == [0, 24_000, 48_000, 72_000])
        #expect(engine.takeGenerated().map(\.step) == [0, 4, 8, 12])
        #expect(engine.generatedCount == 0)
    }

    @Test func aHeldPadIsSilentUntilTheLoopRuns() {
        var engine = engine(Arp(isOn: true, rate: 1))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        #expect(render(&engine, frames: 20_000).left.allSatisfy { $0 == 0 })
    }

    @Test func everyHeldDrumPadRepeats() {
        var engine = engine(Arp(isOn: true, rate: 4))
        engine.apply(.noteOn(track: 0, note: 0, velocity: 100))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 90))
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 30_000)
        let played = engine.takeGenerated()
        #expect(played.map(\.step) == [0, 0, 4, 4])
        #expect(played.map(\.hit.note) == [0, Self.hat, 0, Self.hat])
        #expect(played.map(\.hit.velocity) == [100, 90, 100, 90])
    }

    @Test func aTapLetGoBetweenStepsIsHeardOnce() {
        var engine = engine(Arp(isOn: true, rate: 2))
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 1000)
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.noteOff(track: 0, note: Self.hat))
        let out = render(&engine, frames: 95_000)
        #expect(onsets(out.left) == [11_000])
        #expect(engine.takeGenerated().map(\.step) == [2])
    }

    @Test func lettingGoStopsTheRepeat() {
        var engine = engine(Arp(isOn: true, rate: 2))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 30_000)
        engine.apply(.noteOff(track: 0, note: Self.hat))
        _ = render(&engine, frames: 66_000)
        #expect(engine.takeGenerated().map(\.step) == [0, 2, 4])
    }

    @Test func aSynthLayerPlaysItsHeldNotesInTurn() {
        var engine = engine(Arp(isOn: true, rate: 2, mode: .up, octaves: 2), track: 1)
        for note: UInt8 in [64, 60, 67] { engine.apply(.noteOn(track: 1, note: note, velocity: 100)) }
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 96_000)
        let played = engine.takeGenerated()
        #expect(played.map(\.step) == [0, 2, 4, 6, 8, 10, 12, 14])
        #expect(played.map(\.hit.note) == [60, 64, 67, 72, 76, 79, 60, 64])
        #expect(played.allSatisfy { $0.track == 1 && $0.hit.length == 2 })
    }

    @Test func theArpeggioStartsAgainWithANewHold() {
        var engine = engine(Arp(isOn: true, rate: 1), track: 1)
        engine.apply(.setPlaying(true))
        for note: UInt8 in [60, 64] { engine.apply(.noteOn(track: 1, note: note, velocity: 100)) }
        _ = render(&engine, frames: 17_000)
        for note: UInt8 in [60, 64] { engine.apply(.noteOff(track: 1, note: note)) }
        for note: UInt8 in [60, 64] { engine.apply(.noteOn(track: 1, note: note, velocity: 100)) }
        _ = render(&engine, frames: 6000)
        #expect(engine.takeGenerated().map(\.hit.note) == [60, 64, 60, 60])
    }

    /// The point of collecting the repeats: written into the pattern, they play back as the
    /// very samples that were heard.
    @Test func whatWasPlayedIsWhatTheWrittenPatternPlays() {
        for (track, notes) in [(UInt8(0), [UInt8(0), Self.hat]), (1, [60, 64, 67])] {
            var live = engine(Arp(isOn: true, rate: 2, mode: .upDown, octaves: 2), track: track)
            for note in notes { live.apply(.noteOn(track: track, note: note, velocity: 100)) }
            live.apply(.setPlaying(true))
            let heard = render(&live, frames: 96_000)

            var pattern = PlayPattern(tempo: 120)
            pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, stepCount: pattern.stepCount))
            for played in live.takeGenerated() {
                pattern = pattern.adding(played.hit, track: Int(played.track), step: Int(played.step))
            }
            #expect(pattern.tracks[Int(track)].hitCount == 8 * (track == 0 ? 2 : 1))
            var written = PlayEngine(pattern: pattern)
            written.apply(.setPlaying(true))
            let again = render(&written, frames: 96_000)
            #expect(heard.left == again.left)
            #expect(heard.right == again.right)
        }
    }

    @Test func turnedOffThePadsSoundAtOnceAgain() {
        var engine = engine(Arp(isOn: true, rate: 4))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.setArp(track: 0, arp: Arp(isOn: false)))
        engine.apply(.setPlaying(true))
        #expect(render(&engine, frames: 30_000).left.allSatisfy { $0 == 0 })
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        #expect(onsets(render(&engine, frames: 10_000).left) == [0])
        #expect(engine.takeGenerated().isEmpty)
    }

    @Test func stoppingLetsEverythingGo() {
        var engine = engine(Arp(isOn: true, rate: 4))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 1000)
        engine.apply(.setPlaying(false))
        engine.apply(.setPlaying(true))
        _ = engine.takeGenerated()
        _ = render(&engine, frames: 30_000)
        #expect(engine.takeGenerated().isEmpty)
    }

    @Test func aLayerThatGoesTakesItsRepeatWithIt() {
        var engine = engine(Arp(isOn: true, rate: 4), track: 1)
        engine.apply(.noteOn(track: 1, note: 60, velocity: 100))
        engine.load(PlayPattern(tempo: 120))
        var two = PlayPattern(tempo: 120)
        two.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, stepCount: two.stepCount))
        engine.load(two)
        engine.apply(.setPlaying(true))
        _ = render(&engine, frames: 30_000)
        #expect(engine.takeGenerated().isEmpty)
    }

    @Test func theRendererHandsOverWhatWasPlayed() {
        let renderer = PlayRenderer(pattern: PlayPattern(tempo: 120))
        renderer.send(.setArp(track: 0, arp: Arp(isOn: true, rate: 4)))
        renderer.send(.noteOn(track: 0, note: Self.hat, velocity: 100))
        renderer.send(.setPlaying(true))
        var left = [Float](repeating: 0, count: 512)
        var right = left
        for block in 0..<60 {
            left.withUnsafeMutableBufferPointer { left in
                right.withUnsafeMutableBufferPointer { right in
                    renderer.render(left: left, right: right, hostSeconds: Double(block * 512) / PlayTiming.sampleRate)
                }
            }
        }
        #expect(renderer.takeGenerated().map(\.step) == [0, 4])
        #expect(renderer.takeGenerated().isEmpty)
    }
}
