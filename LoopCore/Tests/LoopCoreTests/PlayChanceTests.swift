import Testing

@testable import LoopCore

/// Chance and ratchets: a hit that plays on some passes, and one that sounds several times in
/// its step.
@Suite struct PlayChanceTests {
    private static let hat: UInt8 = 2
    /// One bar of 4/4 at 120.
    private static let bar = 96_000

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    private func pattern(_ hit: Hit, step: Int = 0, swing: Double = 0) -> PlayPattern {
        PlayPattern(tempo: 120, swing: swing).adding(hit, track: 0, step: step)
    }

    /// What a ratchet should be: the plain hit, and the pad struck again by hand on `frames`.
    private func struck(_ plain: PlayPattern, at frames: [Int], total: Int) -> [Float] {
        var engine = playing(plain)
        var out: [Float] = []
        var done = 0
        for frame in frames + [total] {
            out += render(&engine, frames: frame - done).left
            done = frame
            if frame < total { engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100)) }
        }
        return out
    }

    @Test func aHitWithoutAChanceAlwaysPlays() {
        for pass in 0..<200 {
            #expect(Hit(note: 0).plays(pass: pass, track: 0, step: 0))
            #expect(Hit(note: 0, chance: 100).plays(pass: pass, track: 0, step: 0))
        }
    }

    @Test func aChanceIsAboutThatShareOfThePasses() {
        for chance in [10, 25, 50, 75, 90] {
            let played = (0..<2000).filter { Hit(note: 3, chance: UInt8(chance)).plays(pass: $0, track: 1, step: 5) }.count
            #expect(abs(played - chance * 20) < 120, "chance \(chance) played \(played) of 2000")
        }
    }

    /// Two hats on neighbouring steps must not come and go together.
    @Test func hitsMakeTheirOwnChoices() {
        let hit = Hit(note: 2, chance: 50)
        let passes = 0..<200
        #expect(passes.contains { hit.plays(pass: $0, track: 0, step: 0) != hit.plays(pass: $0, track: 0, step: 1) })
        #expect(passes.contains { hit.plays(pass: $0, track: 0, step: 0) != hit.plays(pass: $0, track: 1, step: 0) })
        #expect(
            passes.contains {
                hit.plays(pass: $0, track: 0, step: 0) != Hit(note: 3, chance: 50).plays(pass: $0, track: 0, step: 0)
            })
    }

    @Test func theEnginePlaysAChanceHitOnThePassesItShould() {
        let hit = Hit(note: Self.hat, chance: 50)
        var engine = playing(pattern(hit))
        var heard: [Bool] = []
        for _ in 0..<16 { heard.append(render(&engine, frames: Self.bar).left.contains { $0 != 0 }) }
        #expect(heard == (0..<16).map { hit.plays(pass: $0, track: 0, step: 0) })
        #expect(heard.contains(true) && heard.contains(false))

        // Started again, the loop makes the same choices.
        engine.apply(.setPlaying(false))
        engine.apply(.allNotesOff)
        _ = render(&engine, frames: 4000)
        engine.apply(.setPlaying(true))
        var again: [Bool] = []
        for _ in 0..<16 { again.append(render(&engine, frames: Self.bar).left.contains { $0 != 0 }) }
        #expect(again == heard)
    }

    @Test(arguments: [2, 3, 4])
    func aRatchetSoundsEvenlyWithinItsStep(times: Int) {
        var engine = playing(pattern(Hit(note: Self.hat, ratchet: UInt8(times)), step: 4))
        let out = render(&engine, frames: Self.bar, block: 777).left
        let frames = (1..<times).map { 24_000 + 6000 * $0 / times }
        #expect(out == struck(pattern(Hit(note: Self.hat), step: 4), at: frames, total: Self.bar))
        // And it is not the plain hit.
        #expect(out != struck(pattern(Hit(note: Self.hat), step: 4), at: [], total: Self.bar))
    }

    /// Swing makes an even step longer and an odd one shorter; a ratchet fills what it has.
    @Test func aRatchetDividesASwungStep() {
        let even = pattern(Hit(note: Self.hat, ratchet: 4), swing: 0.4)
        var engine = playing(even)
        #expect(
            render(&engine, frames: Self.bar).left
                == struck(pattern(Hit(note: Self.hat), swing: 0.4), at: [2100, 4200, 6300], total: Self.bar))

        // Step 1 starts at 8400 and step 2 at 12 000.
        var odd = playing(pattern(Hit(note: Self.hat, ratchet: 2), step: 1, swing: 0.4))
        #expect(
            render(&odd, frames: Self.bar).left
                == struck(pattern(Hit(note: Self.hat), step: 1, swing: 0.4), at: [10_200], total: Self.bar))
    }

    @Test func aRatchetOnTheLastStepEndsBeforeTheLoopDoes() {
        var engine = playing(pattern(Hit(note: Self.hat, ratchet: 3), step: 15))
        let first = render(&engine, frames: Self.bar).left
        #expect(first == struck(pattern(Hit(note: Self.hat), step: 15), at: [92_000, 94_000], total: Self.bar))
        // The second pass has the first's tail at its start and is otherwise the same.
        let second = render(&engine, frames: Self.bar).left
        #expect(Array(second[30_000...]) == Array(first[30_000...]))
    }

    @Test func aRatchetWithAChancePlaysWholeOrNotAtAll() {
        let hit = Hit(note: Self.hat, chance: 50, ratchet: 2)
        var engine = playing(pattern(hit))
        let whole = struck(pattern(Hit(note: Self.hat)), at: [3000], total: 20_000)
        for pass in 0..<12 {
            let out = render(&engine, frames: Self.bar).left
            if hit.plays(pass: pass, track: 0, step: 0) {
                #expect(Array(out[..<20_000]) == whole)
            } else {
                #expect(out.allSatisfy { $0 == 0 })
            }
        }
    }

    @Test func stoppingOrSilencingDropsTheRestOfARatchet() {
        var engine = playing(pattern(Hit(note: Self.hat, ratchet: 4)))
        _ = render(&engine, frames: 1000)
        engine.apply(.allNotesOff)
        #expect(render(&engine, frames: 20_000).left[960...].allSatisfy { $0 == 0 })

        var stopped = playing(pattern(Hit(note: Self.hat, ratchet: 4)))
        _ = render(&stopped, frames: 1000)
        stopped.apply(.setPlaying(false))
        stopped.apply(.allNotesOff)
        _ = render(&stopped, frames: 1000)
        stopped.apply(.setPlaying(true))
        // Started again: the ratchet from the top, and nothing left over from before.
        #expect(
            render(&stopped, frames: 20_000).left
                == struck(pattern(Hit(note: Self.hat)), at: [1500, 3000, 4500], total: 20_000))
    }

    @Test func aMutedLayerRatchetsNothing() {
        var engine = playing(pattern(Hit(note: Self.hat, ratchet: 4)))
        engine.apply(.setTrack(track: 0, patch: 0, octave: 4, volume: 0.8, pan: 0, muted: true))
        #expect(render(&engine, frames: Self.bar).left.allSatisfy { $0 == 0 })
    }

    @Test func aSynthRatchetLetsEachNoteGo() {
        let pattern = PlayPattern(tempo: 120).addingTrack().adding(Hit(note: 57, length: 4, ratchet: 2), track: 1, step: 0)
        var engine = playing(pattern)
        let ratcheted = render(&engine, frames: 12_000).left
        var plain = playing(PlayPattern(tempo: 120).addingTrack().adding(Hit(note: 57, length: 4), track: 1, step: 0))
        let held = render(&plain, frames: 12_000).left
        // The same until the first note is let go (0.9 of half a step), then different.
        #expect(Array(ratcheted[..<2700]) == Array(held[..<2700]))
        #expect(Array(ratcheted[3000...]) != Array(held[3000...]))
    }

    @Test func settingAndClearingOnTheGrid() {
        let pattern = PlayPattern().adding(Hit(note: 0, velocity: 60), track: 0, step: 2)
        let set = pattern.settingChance(50, track: 0, step: 2, note: 0).settingRatchet(3, track: 0, step: 2, note: 0)
        #expect(set.hit(track: 0, step: 2, note: 0) == Hit(note: 0, velocity: 60, chance: 50, ratchet: 3))
        #expect(set.settingChance(100, track: 0, step: 2, note: 0).settingRatchet(1, track: 0, step: 2, note: 0) == pattern)
        #expect(pattern.settingChance(0, track: 0, step: 2, note: 0).hit(track: 0, step: 2, note: 0)?.chance == 1)
        #expect(pattern.settingRatchet(9, track: 0, step: 2, note: 0).hit(track: 0, step: 2, note: 0)?.ratchet == 4)
        #expect(pattern.settingChance(50, track: 0, step: 3, note: 0) == pattern)
        #expect(pattern.settingRatchet(2, track: 0, step: 2, note: 5) == pattern)
        // Velocity leaves them be.
        #expect(set.settingVelocity(90, track: 0, step: 2, note: 0).hit(track: 0, step: 2, note: 0)?.ratchet == 3)
    }

    /// A change of chance or ratchet reaches a playing engine as one command.
    @Test func theEngineIsBroughtToAChangedHit() {
        let old = PlayPattern().adding(Hit(note: 0), track: 0, step: 2).adding(Hit(note: 2), track: 0, step: 2)
        let new = old.settingRatchet(2, track: 0, step: 2, note: 0)
        let commands = PlayPattern.commands(from: old, to: new)
        #expect(commands == [.addHit(track: 0, step: 2, hit: Hit(note: 0, ratchet: 2), live: false)])
        var engine = PlayEngine(pattern: old)
        for command in commands ?? [] { engine.apply(command) }
        #expect(engine.hits(track: 0, step: 2) == new.tracks[0].steps[2])
    }
}
