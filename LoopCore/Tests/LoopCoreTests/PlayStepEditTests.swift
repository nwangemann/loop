import Testing

@testable import LoopCore

@Suite struct PlayStepEditTests {
    @Test func aTapTurnsAStepOnAndASecondTurnsItOff() {
        let empty = PlayPattern(tempo: 120)
        let on = empty.toggling(Hit(note: 2, velocity: 90), track: 0, step: 4)
        #expect(on.hit(track: 0, step: 4, note: 2) == Hit(note: 2, velocity: 90))
        #expect(on.toggling(Hit(note: 2), track: 0, step: 4) == empty)
    }

    @Test func togglingOneNoteLeavesTheOthersOnTheStep() {
        let pattern = PlayPattern(tempo: 120)
            .adding(Hit(note: 0), track: 0, step: 0)
            .toggling(Hit(note: 2), track: 0, step: 0)
        #expect(pattern.tracks[0].steps[0].map(\.note) == [0, 2])
        #expect(pattern.toggling(Hit(note: 0), track: 0, step: 0).tracks[0].steps[0].map(\.note) == [2])
    }

    @Test func velocityIsSetInPlaceAndHeldToItsRange() {
        let pattern = PlayPattern(tempo: 120)
            .adding(Hit(note: 0, length: 3), track: 0, step: 0)
            .adding(Hit(note: 2), track: 0, step: 0)
        let quiet = pattern.settingVelocity(40, track: 0, step: 0, note: 0)
        #expect(quiet.tracks[0].steps[0] == [Hit(note: 0, velocity: 40, length: 3), Hit(note: 2)])
        #expect(pattern.settingVelocity(900, track: 0, step: 0, note: 0).hit(track: 0, step: 0, note: 0)?.velocity == 127)
        #expect(pattern.settingVelocity(-5, track: 0, step: 0, note: 0).hit(track: 0, step: 0, note: 0)?.velocity == 1)
    }

    @Test func whereThereIsNoHitOrNoStepNothingChanges() {
        let pattern = PlayPattern(tempo: 120)
        #expect(pattern.settingVelocity(50, track: 0, step: 0, note: 0) == pattern)
        #expect(pattern.toggling(Hit(note: 0), track: 3, step: 0) == pattern)
        #expect(pattern.toggling(Hit(note: 0), track: 0, step: 99) == pattern)
        #expect(pattern.hit(track: 0, step: 99, note: 0) == nil)
    }

    /// The editor's changes reach a playing engine as commands, like any other edit.
    @Test func stepEditsGoToTheEngineAsCommands() throws {
        let before = PlayPattern(tempo: 120).adding(Hit(note: 0), track: 0, step: 0)
        let after = before.toggling(Hit(note: 2), track: 0, step: 4).settingVelocity(30, track: 0, step: 0, note: 0)
        let commands = try #require(PlayPattern.commands(from: before, to: after))
        var engine = PlayEngine(pattern: before)
        for command in commands { engine.apply(command) }
        #expect(engine.hits(track: 0, step: 0) == [Hit(note: 0, velocity: 30)])
        #expect(engine.hits(track: 0, step: 4) == [Hit(note: 2)])
    }
}
