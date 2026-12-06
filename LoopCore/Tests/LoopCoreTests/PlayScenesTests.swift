import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayScenesTests {
    static let hat: UInt8 = 2
    /// One bar of 4/4 at 120: 6000 frames a step, 96 000 a loop.
    static let loop = 96_000

    /// A: the hat on step 0. B: the hat on step 4. A is on screen.
    private var twoScenes: PlayPattern {
        let a = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 0)
        return a.switchingScene()
            .removing(note: Self.hat, track: 0, step: 0)
            .adding(Hit(note: Self.hat), track: 0, step: 4)
            .switchingScene()
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    // MARK: The pattern

    @Test func theSecondSceneStartsAsACopy() {
        let a = PlayPattern().adding(Hit(note: 0), track: 0, step: 3)
        #expect(!a.hasScenes)
        #expect(a.sceneIndex == 0)
        let b = a.switchingScene()
        #expect(b.hasScenes)
        #expect(b.sceneIndex == 1)
        #expect(b.tracks == a.tracks)
        #expect(b.other == [PlayPattern.Part(steps: a.tracks[0].steps)])
        // With one scene there is only A to show.
        #expect(a.showingScene(1) == a)
    }

    @Test func switchingExchangesStepsAndMotionAndNothingElse() {
        var pattern = PlayPattern(tempo: 120).addingTrack()
            .adding(Hit(note: 40), track: 1, step: 2)
            .settingMotion(Motion(cutoff: 0.5, resonance: 0.2), track: 1, steps: [2])
        pattern = pattern.switchingScene()
            .clearing(track: 1)
            .adding(Hit(note: 52), track: 1, step: 6)
            .settingTrack(1) { $0.volume = 0.3 }
        #expect(pattern.sceneIndex == 1)
        #expect(pattern.tracks[1].steps[6] == [Hit(note: 52)])
        #expect(pattern.tracks[1].motion == nil)
        let back = pattern.switchingScene()
        #expect(back.sceneIndex == 0)
        #expect(back.scene == nil)
        #expect(back.tracks[1].steps[2] == [Hit(note: 40)])
        #expect(back.tracks[1].steps[6].isEmpty)
        #expect(back.tracks[1].motion?[2] == Motion(cutoff: 0.5, resonance: 0.2))
        // A layer's settings are the same in both scenes.
        #expect(back.tracks[1].volume == 0.3)
        #expect(back.switchingScene() == pattern)
        #expect(back.showingScene(0) == back)
    }

    @Test func editsOfStructureKeepBothScenesInStep() {
        let pattern = twoScenes
        let longer = pattern.resized(bars: 2)
        #expect(longer.other?[0].steps.count == 32)
        #expect(longer.other?[0].steps[20] == [Hit(note: Self.hat)])
        #expect(longer.resized(bars: 1) == pattern)

        let more = pattern.addingTrack()
        #expect(more.other?.count == 2)
        #expect(more.other?[1].steps.count == 16)
        #expect(more.validated() == more)

        let waltz = pattern.switchingScene().withMeter(.threeFour)
        #expect(waltz.sceneIndex == 1)
        #expect(waltz.other?[0].steps.count == 12)
        #expect(waltz.isEmpty)
        #expect(waltz.validated() == waltz)
    }

    @Test func emptyCountsBothScenes() {
        let pattern = twoScenes.clearing(track: 0)
        #expect(pattern.sceneIsEmpty)
        #expect(!pattern.isEmpty)
        #expect(pattern.switchingScene().clearing(track: 0).isEmpty)
    }

    // MARK: Saving

    @Test func twoScenesComeBackAsTheyWereSaved() throws {
        let pattern = twoScenes.addingTrack()
            .switchingScene()
            .settingMotion(Motion(cutoff: -0.4, resonance: 0.6), track: 1, steps: [1, 2])
        #expect(pattern.sceneIndex == 1)
        #expect(try PlayPattern.decoded(from: pattern.encoded()) == pattern)
        #expect(pattern.validated() == pattern)
        let back = pattern.switchingScene()
        #expect(try PlayPattern.decoded(from: back.encoded()) == back)
    }

    /// A pattern with one scene writes neither key, and one saved before scenes reads as A.
    @Test func oneSceneWritesNoKeysAndAVersionFourPatternIsRead() throws {
        let json = String(decoding: try PlayPattern().adding(Hit(note: 1), track: 0, step: 1).encoded(), as: UTF8.self)
        #expect(!json.contains("scene"))
        #expect(!json.contains("other"))
        let old = """
            {"version":4,"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
            "mode":"major","tracks":[{"lens":"drums","patch":0,"octave":4,"volume":0.8,"pan":0,"muted":false,\
            "steps":[[{"note":0,"velocity":90,"length":1,"offset":0}],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]}]}
            """
        let pattern = try PlayPattern.decoded(from: Data(old.utf8))
        #expect(pattern.version == PlayPattern.currentVersion)
        #expect(!pattern.hasScenes)
        #expect(pattern.sceneIndex == 0)
        #expect(pattern == PlayPattern(tempo: 120).adding(Hit(note: 0, velocity: 90), track: 0, step: 0))
    }

    @Test func aDamagedSecondSceneIsMadeWholeOrDropped() {
        var damaged = twoScenes
        damaged.other?[0].steps = [[Hit(note: 9), Hit(note: 1, velocity: 0, chance: 0)]]
        damaged.other?[0].motion = [Motion(cutoff: 1, resonance: 1)]
        damaged.scene = 7
        let whole = damaged.validated()
        #expect(whole.other?[0].steps.count == 16)
        #expect(whole.other?[0].steps[0] == [Hit(note: 1, velocity: 1, chance: 1)])
        // A drum layer has no motion, in either scene.
        #expect(whole.other?[0].motion == nil)
        #expect(whole.scene == nil)

        // A part for every layer, or no second scene.
        var short = twoScenes.addingTrack()
        short.other?.removeLast()
        #expect(short.validated().other == nil)
        // B on screen means nothing without a second scene.
        var alone = PlayPattern()
        alone.scene = 1
        #expect(alone.sceneIndex == 0)
        #expect(alone.validated() == PlayPattern())
    }

    // MARK: The engine

    @Test func aSceneAskedForWhilePlayingStartsExactlyAtTheLoopsStart() {
        var engine = playing(twoScenes)
        // Into the first pass, past A's hat, ask for B.
        var heard = render(&engine, frames: 30_000).left
        engine.apply(.setScene(1))
        #expect(engine.editScene == 1)
        #expect(engine.playScene == 0)
        heard += render(&engine, frames: 3 * Self.loop - 30_000).left
        // A's hat on step 0 of the first pass; then B's on step 4 of the second and third, and
        // nothing of A on their step 0.
        #expect(onsets(heard) == [0, Self.loop + 24_000, 2 * Self.loop + 24_000])
        #expect(engine.playScene == 1)
    }

    /// The same change heard through renders cut differently is the same samples: the change
    /// is on a frame, not on a buffer.
    @Test(arguments: [64, 4099, 96_000 * 2])
    func theBlockSizeDoesNotMoveTheChange(block: Int) {
        var one = playing(twoScenes)
        var other = playing(twoScenes)
        _ = render(&one, frames: 50_000)
        _ = render(&other, frames: 50_000, block: 50_000)
        one.apply(.setScene(1))
        other.apply(.setScene(1))
        #expect(render(&one, frames: 2 * Self.loop).left == render(&other, frames: 2 * Self.loop, block: block).left)
    }

    /// From the change on, the loop is what a loop holding only B plays from its start.
    @Test func afterTheChangeItIsTheOtherScenesOwnLoop() {
        var engine = playing(twoScenes)
        _ = render(&engine, frames: Self.loop - 1000)
        engine.apply(.setScene(1))
        _ = render(&engine, frames: 1000)
        #expect(engine.frame == 0)
        #expect(engine.playScene == 1)
        var alone = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 4)
        alone.tracks[0].steps[0] = []
        var only = playing(alone)
        // A's hat has rung out by now, so the two are equal sample for sample.
        #expect(render(&engine, frames: Self.loop).left == render(&only, frames: Self.loop).left)
    }

    @Test func aSceneAskedForWhileStoppedOrAtTheStartPlaysAtOnce() {
        var engine = PlayEngine(pattern: twoScenes)
        engine.apply(.setScene(1))
        #expect(engine.playScene == 1)
        engine.apply(.setPlaying(true))
        // Playing, on frame 0, with nothing of the pass sounded yet.
        engine.apply(.setScene(0))
        #expect(engine.playScene == 0)
        #expect(onsets(render(&engine, frames: Self.loop).left) == [0])
        // Stopping and starting takes up a scene that was waiting.
        _ = render(&engine, frames: 10_000)
        engine.apply(.setScene(1))
        #expect(engine.playScene == 0)
        engine.apply(.setPlaying(false))
        #expect(engine.playScene == 1)
    }

    @Test func editsGoToTheSceneOnScreenWhileTheOtherStillPlays() {
        var engine = playing(twoScenes)
        // Far enough in for A's hat to have rung out.
        _ = render(&engine, frames: 20_000)
        engine.apply(.setScene(1))
        // Step 8 is still ahead in this pass, which is A's: the hit is B's and waits.
        engine.apply(.addHit(track: 0, step: 8, hit: Hit(note: Self.hat), live: true))
        #expect(engine.hits(track: 0, step: 8, scene: 0).isEmpty)
        #expect(engine.hits(track: 0, step: 8, scene: 1) == [Hit(note: Self.hat)])
        let heard = render(&engine, frames: 2 * Self.loop - 20_000).left
        // Nothing more of A, then B: its own hat, and the tap, which was not about to come
        // round when it was made and so is not passed over.
        #expect(onsets(heard).map { $0 + 20_000 } == [Self.loop + 24_000, Self.loop + 48_000])
    }

    /// A tap just before the seam, placed on step 0 of the scene that is waiting, was heard
    /// when it was played and is not played again as the scene starts.
    @Test func aLiveTapAcrossTheSeamIntoAWaitingSceneIsNotDoubled() {
        var pattern = twoScenes.switchingScene()
        pattern = pattern.removing(note: Self.hat, track: 0, step: 4).switchingScene()
        var engine = playing(pattern)
        _ = render(&engine, frames: Self.loop - 2000)
        engine.apply(.setScene(1))
        engine.apply(.addHit(track: 0, step: 0, hit: Hit(note: Self.hat), live: true))
        #expect(onsets(render(&engine, frames: 2000 + Self.loop).left).isEmpty)
        // And from the next pass it plays.
        #expect(onsets(render(&engine, frames: Self.loop).left).count == 1)
    }

    @Test func copyingMakesTheOtherSceneTheSame() {
        let pattern = PlayPattern(tempo: 120).addingTrack()
            .adding(Hit(note: Self.hat), track: 0, step: 4)
            .adding(Hit(note: 50, length: 2), track: 1, step: 2)
            .settingMotion(Motion(cutoff: 0.5, resonance: 0.5), track: 1, steps: [2])
        var engine = PlayEngine(pattern: pattern)
        #expect(engine.hits(track: 0, step: 4, scene: 1).isEmpty)
        engine.apply(.copyScene)
        engine.apply(.setScene(1))
        #expect(engine.hits(track: 0, step: 4) == [Hit(note: Self.hat)])
        #expect(engine.hits(track: 1, step: 2) == [Hit(note: 50, length: 2)])
        engine.apply(.setPlaying(true))
        var loaded = playing(pattern)
        #expect(render(&engine, frames: 2 * Self.loop).left == render(&loaded, frames: 2 * Self.loop).left)
    }

    @Test func loadingTakesBothScenes() {
        let pattern = twoScenes.switchingScene()
        let engine = PlayEngine(pattern: pattern)
        #expect(engine.editScene == 1)
        #expect(engine.playScene == 1)
        #expect(engine.hits(track: 0, step: 4) == [Hit(note: Self.hat)])
        #expect(engine.hits(track: 0, step: 0, scene: 0) == [Hit(note: Self.hat)])
        #expect(engine.hits(track: 0, step: 4, scene: 0).isEmpty)
    }

    @Test func recordedMotionIsTheSceneThatPlays() {
        let pattern = PlayPattern(tempo: 120).addingTrack()
            .adding(Hit(note: 50, length: 16), track: 1, step: 0)
            .settingMotion(Motion(cutoff: 0.8, resonance: 0.3), track: 1, steps: [0])
            .switchingScene()
            .clearingMotion(track: 1)
        // B, with no motion, is on screen and playing.
        var engine = playing(pattern)
        _ = render(&engine, frames: 1000)
        #expect(engine.motion(track: 1) == .rest)
        engine.apply(.setScene(0))
        #expect(engine.motion(track: 1) == .rest)
        _ = render(&engine, frames: Self.loop)
        #expect(engine.motion(track: 1) == Motion(cutoff: 0.8, resonance: 0.3))
    }

    // MARK: Commands

    /// An engine loaded with `old` and given the commands holds both of `new`'s scenes.
    private func expectReached(from old: PlayPattern, to new: PlayPattern, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let commands = PlayPattern.commands(from: old, to: new) else {
            Issue.record("needs a load", sourceLocation: sourceLocation)
            return
        }
        var engine = PlayEngine(pattern: old)
        for command in commands { engine.apply(command) }
        #expect(engine.editScene == new.sceneIndex, sourceLocation: sourceLocation)
        for track in new.tracks.indices {
            for step in 0..<new.stepCount {
                #expect(
                    engine.hits(track: track, step: step) == new.tracks[track].steps[step],
                    "track \(track) step \(step)", sourceLocation: sourceLocation)
                if let other = new.other {
                    #expect(
                        engine.hits(track: track, step: step, scene: 1 - new.sceneIndex) == other[track].steps[step],
                        "other scene, track \(track) step \(step)", sourceLocation: sourceLocation)
                }
            }
        }
    }

    @Test func showingASceneIsOneCommand() {
        let pattern = twoScenes
        #expect(PlayPattern.commands(from: pattern, to: pattern.switchingScene()) == [.setScene(1)])
        #expect(PlayPattern.commands(from: pattern.switchingScene(), to: pattern) == [.setScene(0)])
        // The first time, the engine copies what it has.
        let one = PlayPattern(tempo: 120).adding(Hit(note: 0), track: 0, step: 3)
        #expect(PlayPattern.commands(from: one, to: one.switchingScene()) == [.copyScene, .setScene(1)])
        expectReached(from: one, to: one.switchingScene())
        expectReached(from: pattern, to: pattern.switchingScene())
    }

    /// As an undo does: back to a pattern that showed the other scene, or that had only one.
    @Test func anUndoAcrossAChangeOfSceneNeedsNoLoad() {
        // A was edited, then B put on screen; the undo goes back to A as it was before.
        let before = twoScenes
        let after = before.adding(Hit(note: 5), track: 0, step: 9).switchingScene()
        expectReached(from: after, to: before)
        let one = PlayPattern(tempo: 120).adding(Hit(note: 0), track: 0, step: 3)
        let edited = one.switchingScene().adding(Hit(note: 5), track: 0, step: 9)
        expectReached(from: one, to: edited)
        expectReached(from: edited, to: one)
        #expect(PlayPattern.commands(from: edited, to: one)?.first == .setScene(0))
    }

    /// The scene out of sight is not reached by commands.
    @Test func aChangeToTheSceneOutOfSightNeedsALoad() {
        var changed = twoScenes
        changed.other?[0].steps[9] = [Hit(note: 1)]
        #expect(PlayPattern.commands(from: twoScenes, to: changed) == nil)
    }

    // MARK: Bounce

    @Test func theBounceIsTheSceneOnScreen() {
        let pattern = twoScenes
        let a = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 0)
        let b = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 4)
        #expect(PlayBounce.render(pattern).samples == PlayBounce.render(a).samples)
        #expect(PlayBounce.render(pattern.switchingScene()).samples == PlayBounce.render(b).samples)
    }
}
