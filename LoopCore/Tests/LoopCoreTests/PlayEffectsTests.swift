import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayEffectsTests {
    static let hat: UInt8 = 2

    /// One bar at 120 (6000 frames a step) with a closed hat on step 0, sent to an echo of four
    /// steps: the hat is silent again long before its echo.
    private func echoed(send: Float = 1, steps: Int = 4, feedback: Float = 0.5) -> PlayPattern {
        PlayPattern(tempo: 120)
            .adding(Hit(note: Self.hat), track: 0, step: 0)
            .settingTrack(0) { $0.echo = send }
            .withEffects(PlayEffects(echoSteps: steps, echoFeedback: feedback))
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    private func peak(_ samples: ArraySlice<Float>) -> Float { samples.reduce(0) { max($0, abs($1)) } }

    // MARK: The pattern

    @Test func effectsAreHeldToTheirRanges() {
        #expect(PlayEffects(echoSteps: 9, echoFeedback: 3, reverb: -1) == PlayEffects(echoSteps: 3, echoFeedback: 0.7, reverb: 0))
        #expect(PlayEffects(echoFeedback: .nan, reverb: .infinity) == PlayEffects())
        let pattern = PlayPattern()
        #expect(pattern.fx == PlayEffects())
        // Effects as a new pattern has them are not kept: the two are equal.
        #expect(pattern.withEffects(PlayEffects(reverb: 0.5)).withEffects(PlayEffects()) == pattern)
        #expect(pattern.withEffects(PlayEffects(reverb: 0.5)).fx.reverb == 0.5)
        // A send of nothing is no send, and one over the top is held.
        #expect(pattern.settingTrack(0) { $0.echo = 0 } == pattern)
        #expect(pattern.settingTrack(0) { $0.echo = 3 }.tracks[0].echo == 1)
        #expect(!pattern.hasEcho && pattern.settingTrack(0) { $0.echo = 0.2 }.hasEcho)
        // Another meter keeps them, and the key.
        let kept = echoed().withKey(tonic: 9, mode: "minor").withEffects(PlayEffects(reverb: 0.3)).withMeter(.threeFour)
        #expect(kept.fx.reverb == 0.3 && kept.tracks[0].echo == 1 && kept.tonic == 9 && kept.mode == "minor")
    }

    @Test func effectsAreSavedAndReadBack() throws {
        let pattern = echoed(send: 0.6, steps: 2, feedback: 0.3).withEffects(PlayEffects(echoSteps: 2, echoFeedback: 0.3, reverb: 0.4))
        #expect(try PlayPattern.decoded(from: pattern.encoded()) == pattern)
        #expect(pattern.validated() == pattern)
        let plain = String(decoding: try PlayPattern().encoded(), as: UTF8.self)
        #expect(!plain.contains("echo") && !plain.contains("effects"))
    }

    /// A pattern saved before there were effects has no such keys; a damaged one is made whole.
    @Test func olderAndDamagedPatternsAreRead() throws {
        func json(version: Int, extra: String, track: String) -> Data {
            Data(
                """
                {"version":\(version),"tempo":120,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,\
                "mode":"major"\(extra),"tracks":[{"lens":"drums","patch":0,"octave":4,"volume":0.8,"pan":0,"muted":false\(track),\
                "steps":[[{"note":2,"velocity":100,"length":1,"offset":0}],[],[],[],[],[],[],[],[],[],[],[],[],[],[],[]]}]}
                """.utf8)
        }
        let old = try PlayPattern.decoded(from: json(version: 3, extra: "", track: ""))
        #expect(old.version == PlayPattern.currentVersion)
        #expect(old == PlayPattern(tempo: 120).adding(Hit(note: 2), track: 0, step: 0))

        let damaged = try PlayPattern.decoded(
            from: json(
                version: 4, extra: #","effects":{"echoSteps":40,"echoFeedback":5,"reverb":-2}"#, track: #","echo":7"#))
        #expect(damaged.fx == PlayEffects(echoSteps: 3, echoFeedback: 0.7, reverb: 0))
        #expect(damaged.tracks[0].echo == 1)
        let nothing = try PlayPattern.decoded(
            from: json(
                version: 4, extra: #","effects":{"echoSteps":3,"echoFeedback":0.4,"reverb":0}"#, track: #","echo":-1"#))
        #expect(nothing.effects == nil && nothing.tracks[0].echo == nil)
    }

    // MARK: The echo

    @Test func echoesComeBackInTimeEachQuieter() {
        var engine = playing(echoed())
        let out = render(&engine, frames: 96_000).left
        // The hat, then its echoes four steps apart.
        #expect(onsets(out) == [0, 24_000, 48_000, 72_000])
        // The first echo is the hat as it was sent; each after is half the one before.
        #expect(Array(out[24_000..<40_000]) == Array(out[0..<16_000]))
        let first = peak(out[24_000..<40_000])
        #expect(abs(peak(out[48_000..<64_000]) / first - 0.5) < 1e-4)
        #expect(abs(peak(out[72_000..<88_000]) / first - 0.25) < 1e-4)
    }

    @Test func theEchoKeepsTimeWithTheTempoAndItsSetting() {
        // The hat rings for about 14 600 frames, so echoes nearer than that run into each other.
        var shorter = playing(echoed(steps: 3))
        #expect(onsets(render(&shorter, frames: 50_000).left) == [0, 18_000, 36_000])

        // At 60 a step is 12 000 frames, and four of them 48 000.
        var slow = playing(echoed().withTempo(60))
        #expect(Array(onsets(render(&slow, frames: 100_000).left).prefix(3)) == [0, 48_000, 96_000])

        // A new time by command: echoes already on their way are dropped, new ones keep it.
        var changed = playing(echoed(feedback: 0))
        _ = render(&changed, frames: 16_000)
        changed.apply(.setEcho(steps: 3, feedback: 0))
        let out = render(&changed, frames: 176_000).left
        // Nothing at 24 000, where the first hat's echo was due. Then the hat of the second
        // pass at 96 000 (80 000 from here) and its one echo, 18 000 on.
        #expect(onsets(out) == [80_000, 98_000])
    }

    @Test func aLayerSendsOnlyWhatItIsSetTo() {
        var plain = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 0)
        var dry = playing(plain)
        let reference = render(&dry, frames: 96_000)
        // Effects set and nothing sent: the engine's samples are what they always were.
        var unsent = playing(plain.withEffects(PlayEffects(echoSteps: 2, echoFeedback: 0.7, reverb: 0.5)))
        #expect(render(&unsent, frames: 96_000).left == reference.left)

        // Half a send is half an echo.
        var half = playing(echoed(send: 0.5))
        let out = render(&half, frames: 96_000).left
        #expect(abs(peak(out[24_000..<40_000]) / peak(out[0..<16_000]) - 0.5) < 1e-4)

        // A muted layer sends nothing, and the send follows the layer's place between the ears.
        plain = echoed().settingTrack(0) { $0.muted = true }
        var muted = playing(plain)
        #expect(render(&muted, frames: 96_000).left.allSatisfy { $0 == 0 })
        var leftOnly = playing(echoed().settingTrack(0) { $0.pan = -1 })
        let sides = render(&leftOnly, frames: 48_000)
        #expect(onsets(sides.left) == [0, 24_000])
        #expect(peak(sides.right[...]) < 1e-6)
    }

    @Test func theEchoIsTheSameSamplesHoweverTheRenderIsCut() {
        let pattern = echoed(send: 0.8, steps: 3, feedback: 0.6)
            .adding(Hit(note: 0), track: 0, step: 6)
            .addingTrack()
            .adding(Hit(note: 45, length: 3), track: 1, step: 2)
            .settingTrack(1) { $0.echo = 0.5 }
        var whole = playing(pattern)
        let out = render(&whole, frames: 250_000, block: 512)
        for block in [64, 4099] {
            var engine = playing(pattern)
            #expect(render(&engine, frames: 250_000, block: block).left == out.left)
        }
        #expect(out.left.allSatisfy { abs($0) <= 1 } && out.right.allSatisfy { abs($0) <= 1 })
    }

    @Test func stoppingLetsTheEchoesRingAndSilencingEndsThem() {
        var engine = playing(echoed())
        _ = render(&engine, frames: 12_000)
        engine.apply(.setPlaying(false))
        // The hat's own end, then its echo where it was due.
        #expect(onsets(render(&engine, frames: 24_000).left) == [0, 12_000])
        engine.apply(.allNotesOff)
        #expect(render(&engine, frames: 96_000).left.allSatisfy { $0 == 0 })
    }

    // MARK: Commands

    @Test func effectsGoAsCommands() throws {
        let plain = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 0)
        let wet = echoed(send: 0.7, steps: 2, feedback: 0.6)
        #expect(
            PlayPattern.commands(from: plain, to: wet) == [.setEcho(steps: 2, feedback: 0.6), .setSend(track: 0, echo: 0.7)])
        #expect(PlayPattern.commands(from: wet, to: wet.settingTrack(0) { $0.echo = nil }) == [.setSend(track: 0, echo: 0)])
        // The reverb is not the engine's to set.
        #expect(PlayPattern.commands(from: wet, to: wet.withEffects(PlayEffects(echoSteps: 2, echoFeedback: 0.6, reverb: 1))) == [])

        let commands = try #require(PlayPattern.commands(from: plain, to: wet))
        var patched = PlayEngine(pattern: plain)
        for command in commands { patched.apply(command) }
        patched.apply(.setPlaying(true))
        var loaded = playing(wet)
        #expect(render(&patched, frames: 200_000).left == render(&loaded, frames: 200_000).left)
    }

    // MARK: The bounce

    @Test func aBounceWithAnEchoHasItsTailAtTheStart() {
        // A hat on the last step: its echoes fall after the loop's end, so at its start.
        var pattern = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 15)
        // Without one, only the hat's own end wraps round.
        #expect(PlayBounce.render(pattern).samples[10_000..<80_000].allSatisfy { $0 == 0 })
        pattern = pattern.settingTrack(0) { $0.echo = 1 }.withEffects(PlayEffects(echoSteps: 4, echoFeedback: 0.5))
        let audio = PlayBounce.render(pattern)
        #expect(audio.samples.count == 96_000)
        #expect(Array(onsets(audio.samples).prefix(3)) == [0, 18_000, 42_000])
    }

    /// Stepped round, the reverb unit passes the engine's samples: the offline path adds no
    /// gain and no delay of its own.
    @Test func theOfflinePathIsTheEnginesOwnSound() throws {
        let pattern = echoed().adding(Hit(note: 0), track: 0, step: 8)
        let dry = PlayBounce.dry(pattern, passes: 2).samples
        let offline = try PlayBounce.throughReverb(pattern, passes: 2, amount: 0).samples
        #expect(offline.count == dry.count)
        #expect(zip(offline, dry).allSatisfy { abs($0 - $1) < 1e-6 })
    }

    @Test func aBounceWithReverbHasTheRoomInIt() throws {
        let pattern = PlayPattern(tempo: 120).adding(Hit(note: Self.hat), track: 0, step: 0)
        let dry = PlayBounce.render(pattern).samples
        let wet = PlayBounce.render(pattern.withEffects(PlayEffects(reverb: 1))).samples
        #expect(wet.count == dry.count)
        #expect(wet.allSatisfy { $0.isFinite && abs($0) <= 1 })
        // The hat is over in a third of a second; the room is still sounding half a bar later.
        #expect(peak(dry[40_000..<60_000]) == 0)
        #expect(peak(wet[40_000..<60_000]) > 1e-4)
        // The sound itself is still there, a little quieter for the room mixed in.
        #expect(peak(wet[0..<6000]) > 0.3 * peak(dry[0..<6000]))
    }
}
