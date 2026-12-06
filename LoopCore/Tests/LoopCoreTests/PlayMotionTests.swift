import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayMotionTests {
    private static let low = Motion(cutoff: -1, resonance: 0)
    private static let high = Motion(cutoff: 1, resonance: 1)

    /// One bar at 120 with a lead holding a note for the whole of it on layer 1.
    private func held(swing: Double = 0) -> PlayPattern {
        PlayPattern(tempo: 120, swing: swing)
            .addingTrack()
            .settingTrack(1) { $0.patch = 2 }
            .adding(Hit(note: 57, length: 16), track: 1, step: 0)
    }

    /// The same with the filter swept from closed at the start to open and sharp half way.
    private func swept(swing: Double = 0) -> PlayPattern {
        held(swing: swing)
            .settingMotion(Self.low, track: 1, step: 0)
            .settingMotion(Self.high, track: 1, step: 8)
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    private func energy(_ samples: [Float]) -> Float { samples.reduce(0) { $0 + $1 * $1 } }

    // MARK: The pattern

    @Test func pointsAreHeldToTheSurface() {
        #expect(Motion(cutoff: 4, resonance: -2) == Motion(cutoff: 1, resonance: 0))
        #expect(Motion(cutoff: .nan, resonance: .infinity) == .rest)
    }

    @Test func aLayerWithNoPointsHasNoMotion() {
        let plain = held()
        let moved = plain.settingMotion(Self.high, track: 1, steps: [3, 4, 99])
        #expect(moved.motionCount(track: 1) == 2)
        #expect(moved.motion(track: 1, step: 4) == Self.high)
        #expect(moved.motion(track: 1, step: 5) == nil)
        #expect(moved.tracks[1].motion?.count == 16)
        // Taking the points away again leaves the pattern as it was, not a lane of nothing.
        #expect(moved.settingMotion(nil, track: 1, steps: [3, 4]) == plain)
        #expect(moved.clearingMotion(track: 1) == plain)
        #expect(plain.clearingMotion(track: 1) == plain)
        // Drums have no filter to move, and a layer that is not there has nothing.
        #expect(plain.settingMotion(Self.high, track: 0, step: 0) == plain)
        #expect(plain.settingMotion(Self.high, track: 7, step: 0) == plain)
        #expect(!plain.hasMotion(track: 1) && moved.hasMotion(track: 1))
    }

    @Test func otherEditsCarryOrDropTheMotion() {
        let moved = swept()
        let longer = moved.resized(bars: 2)
        #expect(longer.tracks[1].motion?.count == 32)
        #expect(longer.motion(track: 1, step: 24) == Self.high)
        #expect(longer.resized(bars: 1) == moved)
        #expect(moved.withMeter(.threeFour).tracks[1].motion == nil)
        #expect(moved.clearing(track: 1).tracks[1].motion == nil)
        // A setting leaves it alone, even one that tries not to.
        #expect(moved.settingTrack(1) { $0.motion = nil; $0.volume = 0.3 }.tracks[1].motion == moved.tracks[1].motion)
        #expect(moved.adding(Hit(note: 60), track: 1, step: 2).tracks[1].motion == moved.tracks[1].motion)
    }

    @Test func betweenPointsTheFilterMovesInALine() throws {
        let pattern = swept()
        // Step 4 is half way from step 0 to step 8; step 12 half way back round to step 0.
        let quarter = try #require(pattern.motion(track: 1, frame: 24_000))
        #expect(abs(quarter.cutoff) < 1e-6 && abs(quarter.resonance - 0.5) < 1e-6)
        let last = try #require(pattern.motion(track: 1, frame: 72_000))
        #expect(abs(last.cutoff) < 1e-6 && abs(last.resonance - 0.5) < 1e-6)
        #expect(pattern.motion(track: 1, frame: 0) == Self.low)
        #expect(pattern.motion(track: 1, frame: 48_000) == Self.high)
        // One point is the whole loop; none is no motion.
        let still = held().settingMotion(Self.high, track: 1, step: 5)
        #expect(still.motion(track: 1, frame: 100) == Self.high)
        #expect(still.motion(track: 1, frame: 90_000) == Self.high)
        #expect(held().motion(track: 1, frame: 100) == nil)
    }

    // MARK: Saving

    @Test func motionIsSavedAndReadBack() throws {
        let pattern = swept()
        #expect(try PlayPattern.decoded(from: pattern.encoded()) == pattern)
        #expect(pattern.validated() == pattern)
        // A layer without motion writes no key for it.
        #expect(!String(decoding: try held().encoded(), as: UTF8.self).contains("motion"))
    }

    /// A pattern saved before layers had motion: the JSON has no such key.
    @Test func aVersionTwoPatternIsRead() throws {
        let old = """
            {"version":2,"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
            "mode":"major","tracks":[{"lens":"synth","patch":1,"octave":2,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[{"note":40,"velocity":90,"length":2,"offset":0,"chance":50}],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]}]}
            """
        let pattern = try PlayPattern.decoded(from: Data(old.utf8))
        #expect(pattern.version == PlayPattern.currentVersion)
        #expect(pattern.tracks[0].motion == nil)
        #expect(pattern.tracks[0].steps[0] == [Hit(note: 40, velocity: 90, length: 2, chance: 50)])
    }

    @Test func damagedMotionIsMadeWhole() throws {
        // Points off the surface, a lane of the wrong length, and motion on the drums.
        let damaged = """
            {"version":3,"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
            "mode":"major","tracks":[\
            {"lens":"drums","patch":0,"octave":4,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]],"motion":[{"cutoff":1,"resonance":1}]},\
            {"lens":"synth","patch":1,"octave":2,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]],"motion":[null,{"cutoff":9,"resonance":-3}]},\
            {"lens":"synth","patch":1,"octave":2,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]],"motion":[null,null,null]}]}
            """
        let whole = try PlayPattern.decoded(from: Data(damaged.utf8))
        #expect(whole.tracks[0].motion == nil)
        #expect(whole.tracks[1].motion?.count == 16)
        #expect(whole.motion(track: 1, step: 1) == Motion(cutoff: 1, resonance: 0))
        #expect(whole.motionCount(track: 1) == 1)
        #expect(whole.tracks[2].motion == nil)
        var engine = playing(whole)
        #expect(render(&engine, frames: 9000).left.allSatisfy { $0 == 0 })
    }

    // MARK: The engine

    @Test func aFingerOnTheSurfaceMovesTheFilter() {
        var plain = playing(held())
        var closed = playing(held())
        closed.apply(.touchMotion(track: 1, motion: Self.low))
        var sharp = playing(held())
        sharp.apply(.touchMotion(track: 1, motion: Motion(cutoff: 0, resonance: 1)))
        let rest = render(&plain, frames: 48_000).left
        let dull = render(&closed, frames: 48_000).left
        let ringing = render(&sharp, frames: 48_000).left
        // Three octaves down, a saw keeps its lowest harmonics and loses the rest: how much one
        // sample differs from the next is a measure of what is high in it.
        func edges(_ samples: [Float]) -> Float { energy(zip(samples.dropFirst(), samples).map { $0 - $1 }) }
        #expect(edges(dull) < 0.25 * edges(rest))
        #expect(edges(ringing) > edges(rest))
        #expect(ringing != rest)
        #expect(closed.motion(track: 1) == Self.low)

        // The finger lifts: the next note is the patch again.
        closed.apply(.touchMotion(track: 1, motion: nil))
        #expect(closed.motion(track: 1) == .rest)
        _ = render(&closed, frames: 48_000)
        _ = render(&plain, frames: 48_000)
        #expect(render(&closed, frames: 48_000).left == render(&plain, frames: 48_000).left)
    }

    /// A point recorded on one step holds the filter there all the way round: the same samples
    /// as a finger that never moves.
    @Test func oneRecordedPointSoundsLikeAFingerHeldThere() {
        let point = Motion(cutoff: -0.5, resonance: 0.6)
        var recorded = playing(held().settingMotion(point, track: 1, step: 6))
        var touched = playing(held())
        touched.apply(.touchMotion(track: 1, motion: point))
        var plain = playing(held())
        let out = render(&recorded, frames: 200_000)
        #expect(out.left == render(&touched, frames: 200_000).left)
        #expect(out.left != render(&plain, frames: 200_000).left)
    }

    @Test(arguments: [0.0, 0.3])
    func theEngineFollowsThePatternsLine(swing: Double) throws {
        let pattern = swept(swing: swing).settingMotion(Motion(cutoff: 0.2, resonance: 0.1), track: 1, step: 13)
        var engine = playing(pattern)
        var checked = 0
        // Two passes and a bit, looked at every 1777 frames: across steps, points and the seam.
        while checked < 120 {
            let expected = try #require(pattern.motion(track: 1, frame: Double(engine.frame)))
            let found = engine.motion(track: 1)
            #expect(abs(found.cutoff - expected.cutoff) < 1e-5, "frame \(engine.frame)")
            #expect(abs(found.resonance - expected.resonance) < 1e-5, "frame \(engine.frame)")
            _ = render(&engine, frames: 1777, block: 1777)
            checked += 1
        }
        #expect(engine.loopCount >= 2)
    }

    @Test func aSweepIsTheSameSamplesHoweverItIsCutAndEveryPass() {
        let pattern = swept(swing: 0.2)
        let loop = pattern.timing.loopFrames
        var whole = playing(pattern)
        let out = render(&whole, frames: 3 * loop, block: 512).left
        for block in [64, 4099] {
            var engine = playing(pattern)
            #expect(render(&engine, frames: 3 * loop, block: block).left == out)
        }
        // The first pass starts from silence; after it the loop repeats exactly.
        #expect(Array(out[loop..<2 * loop]) == Array(out[2 * loop..<3 * loop]))
        // And the sweep is heard: it is not the plain note.
        var plain = playing(held(swing: 0.2))
        #expect(render(&plain, frames: 3 * loop).left != out)
    }

    @Test func recordedMotionWaitsForTheLoopToPlay() {
        var engine = PlayEngine(pattern: swept())
        #expect(engine.motion(track: 1) == .rest)
        engine.apply(.setPlaying(true))
        #expect(engine.motion(track: 1) == Self.low)
    }

    @Test func theSharpestFilterStaysWithinTheCeiling() {
        var pattern = held()
        for (place, note) in [45, 52, 57, 61, 64, 69].enumerated() {
            pattern = pattern.adding(Hit(note: UInt8(note), velocity: 127, length: 16), track: 1, step: place)
        }
        var engine = playing(pattern.settingTrack(1) { $0.volume = 1 })
        engine.apply(.touchMotion(track: 1, motion: Motion(cutoff: 0.4, resonance: 1)))
        let out = render(&engine, frames: 96_000).left
        #expect(out.allSatisfy { abs($0) <= 1 })
        #expect(out.contains { $0 != 0 })
    }

    // MARK: Commands

    /// Commands bring an engine to the same sound as loading the new pattern.
    private func expectReached(from old: PlayPattern, to new: PlayPattern, commands count: Int) throws {
        let commands = try #require(PlayPattern.commands(from: old, to: new))
        #expect(commands.count == count)
        var patched = PlayEngine(pattern: old)
        for command in commands { patched.apply(command) }
        patched.apply(.setPlaying(true))
        var loaded = playing(new)
        #expect(render(&patched, frames: 200_000).left == render(&loaded, frames: 200_000).left)
    }

    @Test func motionEditsGoAsCommands() throws {
        let plain = held()
        let moved = swept()
        try expectReached(from: plain, to: moved, commands: 2)
        try expectReached(from: moved, to: moved.settingMotion(Motion(cutoff: 0.3, resonance: 0.2), track: 1, step: 8), commands: 1)
        try expectReached(from: moved, to: moved.settingMotion(nil, track: 1, step: 8), commands: 1)
        try expectReached(from: moved, to: plain, commands: 1)
        #expect(PlayPattern.commands(from: moved, to: plain) == [.clearMotion(1)])
        // Emptying a layer takes its notes and its motion.
        #expect(PlayPattern.commands(from: moved, to: moved.clearing(track: 1)) == [.clearMotion(1), .clearTrack(1)])
        // A new length is a load, as ever.
        #expect(PlayPattern.commands(from: moved, to: moved.resized(bars: 2)) == nil)
    }
}
