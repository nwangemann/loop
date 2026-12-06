import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayBackingTests {
    /// What a backing at full volume is multiplied by in each channel.
    private static let gain: Float = 0.707_106_77

    private func played(_ engine: inout PlayEngine, frames: Int, block: Int = 512) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in
                var done = 0
                while done < frames {
                    let count = min(block, frames - done)
                    engine.render(
                        left: UnsafeMutableBufferPointer(rebasing: left[done..<done + count]),
                        right: UnsafeMutableBufferPointer(rebasing: right[done..<done + count]))
                    done += count
                }
            }
        }
        #expect(left == right)
        return left
    }

    /// One bar at 120: 96 000 frames.
    private func engine(backing: [Float], volume: Float = 1) -> PlayEngine {
        var engine = PlayEngine(pattern: PlayPattern(tempo: 120))
        engine.setBacking(backing)
        engine.apply(.setBacking(volume: volume, muted: false))
        return engine
    }

    /// A slow wave with `cycles` in `count` samples: smooth, so reading between samples is close.
    private func wave(_ count: Int, cycles: Double = 3) -> [Float] {
        (0..<count).map { Float(sin(2 * .pi * cycles * Double($0) / Double(count))) * 0.5 }
    }

    /// A backing as long as the loop is played sample for sample, pass after pass, once it has
    /// faded in.
    @Test func itPlaysOncePerPassOfTheLoop() {
        let loop = wave(96_000)
        var engine = engine(backing: loop)
        #expect(engine.backingFrames == 96_000)
        engine.apply(.setPlaying(true))
        let out = played(&engine, frames: 192_000)
        for frame in stride(from: 4000, to: 192_000, by: 997) {
            #expect(abs(out[frame] - loop[frame % 96_000] * Self.gain) < 1e-4)
        }
        // It comes in over a few milliseconds, not at once.
        #expect(abs(out[1]) < 0.01)
    }

    /// A loop recorded at another rate, or at a slightly different tempo, is stretched over the
    /// pattern's pass: half as many samples last as long, and so does a tenth more.
    @Test(arguments: [48_000, 105_600, 88_200]) func anyLengthFillsOnePass(count: Int) {
        var engine = engine(backing: wave(count))
        engine.apply(.setPlaying(true))
        let out = played(&engine, frames: 192_000)
        let expected = wave(96_000)
        for frame in stride(from: 4000, to: 192_000, by: 997) {
            #expect(abs(out[frame] - expected[frame % 96_000] * Self.gain) < 2e-3)
        }
    }

    /// Stopped, it is silent; stopping fades it out to exact silence in a few milliseconds, and
    /// it starts again from the loop's start.
    @Test func itStopsAndStartsWithTheLoop() {
        var engine = engine(backing: wave(96_000, cycles: 300))
        #expect(played(&engine, frames: 4800).allSatisfy { $0 == 0 })
        engine.apply(.setPlaying(true))
        #expect(played(&engine, frames: 24_000).contains { abs($0) > 0.2 })
        engine.apply(.setPlaying(false))
        let tail = played(&engine, frames: 9600)
        #expect(tail[..<48].contains { abs($0) > 0.05 })
        #expect(tail[4800...].allSatisfy { $0 == 0 })
        engine.apply(.setPlaying(true))
        var fresh = self.engine(backing: wave(96_000, cycles: 300))
        fresh.apply(.setPlaying(true))
        #expect(played(&engine, frames: 9600) == played(&fresh, frames: 9600))
    }

    /// The same samples however the render is cut.
    @Test func aRenderIsTheSameInAnyBlocks() {
        var small = engine(backing: wave(88_200, cycles: 50))
        var large = engine(backing: wave(88_200, cycles: 50))
        small.apply(.setPlaying(true))
        large.apply(.setPlaying(true))
        #expect(played(&small, frames: 150_000, block: 64) == played(&large, frames: 150_000, block: 4099))
    }

    @Test func itHasAVolumeAndAMute() {
        let loop = wave(96_000)
        var half = engine(backing: loop, volume: 0.5)
        half.apply(.setPlaying(true))
        let out = played(&half, frames: 48_000)
        #expect(abs(out[24_000] - loop[24_000] * Self.gain * 0.5) < 1e-4)
        half.apply(.setBacking(volume: 0.5, muted: true))
        let muted = played(&half, frames: 48_000)
        #expect(muted[4800...].allSatisfy { $0 == 0 })
        // Unmuted, it is where the loop is, not where it was muted.
        half.apply(.setBacking(volume: 1, muted: false))
        let back = played(&half, frames: 48_000)
        #expect(abs(back[40_000] - loop[40_000] * Self.gain) < 1e-4)
    }

    /// At another tempo the backing still fills one pass: it is slowed or sped with the steps.
    @Test func itFollowsTheTempo() {
        var engine = engine(backing: wave(96_000))
        engine.load(PlayPattern(tempo: 60))
        engine.apply(.setPlaying(true))
        let out = played(&engine, frames: 192_000)
        let expected = wave(192_000)
        for frame in stride(from: 4000, to: 192_000, by: 997) {
            #expect(abs(out[frame] - expected[frame] * Self.gain) < 1e-3)
        }
    }

    /// Taken away, it is gone, and the pattern's own sound is as it was without one.
    @Test func noBackingChangesNothing() {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks[0].steps[0] = [Hit(note: 0)]
        var with = PlayEngine(pattern: pattern)
        with.setBacking(wave(96_000))
        with.setBacking([])
        var without = PlayEngine(pattern: pattern)
        with.apply(.setPlaying(true))
        without.apply(.setPlaying(true))
        #expect(played(&with, frames: 96_000) == played(&without, frames: 96_000))
    }

    /// The renderer swaps a backing in between renders.
    @Test func theRendererLoadsOne() {
        let renderer = PlayRenderer(pattern: PlayPattern(tempo: 120))
        renderer.loadBacking(wave(96_000, cycles: 300))
        renderer.send(.setPlaying(true))
        var left = [Float](repeating: 0, count: 9600)
        var right = left
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in renderer.render(left: left, right: right, hostSeconds: 0) }
        }
        #expect(left.contains { abs($0) > 0.2 })
    }

    // MARK: The pattern's side

    private static let loop = UUID()

    /// A four-bar loop at 96 gives four bars at 96; one that was read a little off the mark
    /// gets the tempo that makes a pass exactly its length, not the round number.
    @Test func aPatternTakesTheLoopsLengthAndTempo() {
        let exact = PlayPattern().backed(by: Self.loop, seconds: 10, tempo: 96, beatsPerBar: 4)
        #expect(exact.bars == 4)
        #expect(exact.tempo == 96)
        #expect(exact.backing == PlayPattern.Backing(loop: Self.loop))

        let near = PlayPattern().backed(by: Self.loop, seconds: 10.07, tempo: 95, beatsPerBar: 4)
        #expect(near.bars == 4)
        #expect(abs(near.tempo - 16 * 60 / 10.07) < 1e-9)
        #expect(abs(Double(near.timing.loopFrames) / PlayTiming.sampleRate - 10.07) < 0.001)
    }

    /// Three bars are not a length the pads have: the nearest in tempo that is, is taken, and
    /// the loop still fills one pass.
    @Test func aLengthThePadsDoNotHaveGoesToTheNearest() {
        let pattern = PlayPattern().backed(by: Self.loop, seconds: 6, tempo: 120, beatsPerBar: 4)
        #expect(pattern.bars == 4)
        #expect(pattern.tempo == 160)
        // A tempo out of range is not chosen while one in range will do.
        let slow = PlayPattern().backed(by: Self.loop, seconds: 16, tempo: 30, beatsPerBar: 4)
        #expect(slow.bars == 4)
        #expect(slow.tempo == 60)
    }

    /// An empty pattern takes a waltz's meter; one with hits keeps its own and its hits.
    @Test func theMeterFollowsOnlyAnEmptyPattern() {
        let waltz = PlayPattern().backed(by: Self.loop, seconds: 6, tempo: 120, beatsPerBar: 3)
        #expect(waltz.meter == .threeFour)
        #expect(waltz.bars == 4)
        #expect(waltz.tempo == 120)

        let kept = PlayPattern().adding(Hit(note: 0), track: 0, step: 4)
            .backed(by: Self.loop, seconds: 6, tempo: 120, beatsPerBar: 3)
        #expect(kept.meter == .fourFour)
        #expect(kept.tracks[0].hitCount == kept.bars)
        // No reading at all: the pattern's own tempo is the aim.
        let unread = PlayPattern(tempo: 100).backed(by: Self.loop, seconds: 4.8)
        #expect(unread.bars == 2)
        #expect(unread.tempo == 100)
    }

    /// The choice is saved with the pattern, comes back whole, and an older file has none.
    @Test func theChoiceIsKeptWithThePattern() throws {
        var pattern = PlayPattern().backed(by: Self.loop, seconds: 10.07, tempo: 95, beatsPerBar: 4)
        pattern.backing?.muted = true
        let back = try PlayPattern.decoded(from: pattern.encoded())
        #expect(back == pattern)
        #expect(back.version == 7)

        var loud = pattern
        loud.backing?.volume = 7
        #expect(loud.validated().backing?.volume == 1)

        let older = Data(#"{"version":6,"tempo":100,"meter":{"beatsPerBar":4,"stepsPerBeat":4},"bars":1,"swing":0,"tonic":0,"mode":"major","tracks":[]}"#.utf8)
        #expect(try PlayPattern.decoded(from: older).backing == nil)
        // A change of meter empties the loop but leaves it backed.
        #expect(pattern.withMeter(.threeFour).backing == pattern.backing)
        #expect(pattern.withBacking(nil).backing == nil)
    }

    /// A transposed loop takes the pads' key with it, there and back, and is held to an octave.
    @Test func transposingTheLoopMovesThePadsKey() throws {
        let pattern = PlayPattern().backed(by: Self.loop, seconds: 8, tempo: 120).withKey(tonic: 9, mode: "minor")
        let up = pattern.withBackingTransposed(5)
        #expect(up.backing?.transpose == 5)
        #expect(up.tonic == 2)
        #expect(up.mode == "minor")
        #expect(up.withBackingTransposed(-2).tonic == 7)
        #expect(up.withBackingTransposed(0) == pattern)
        #expect(pattern.withBackingTransposed(40).backing?.transpose == 12)
        #expect(PlayPattern().withBackingTransposed(3) == PlayPattern())
        #expect(try PlayPattern.decoded(from: up.encoded()) == up)
        // It is not the engine's to do: no command, and no load.
        #expect(PlayPattern.commands(from: pattern, to: up) == [])
        var wild = up
        wild.backing?.transpose = -99
        #expect(wild.validated().backing?.transpose == -12)
    }

    /// Volume and mute reach a playing engine as a command; a pattern loaded whole brings them too.
    @Test func volumeAndMuteGoByCommand() {
        let old = PlayPattern(tempo: 120).withBacking(.init(loop: Self.loop, volume: 1))
        var new = old
        new.backing?.volume = 0.5
        #expect(PlayPattern.commands(from: old, to: new) == [.setBacking(volume: 0.5, muted: false)])
        #expect(PlayPattern.commands(from: old, to: old.withBacking(nil)) == [])

        let loop = wave(96_000)
        var commanded = PlayEngine(pattern: old)
        commanded.setBacking(loop)
        for command in PlayPattern.commands(from: old, to: new) ?? [] { commanded.apply(command) }
        var loaded = PlayEngine(pattern: new)
        loaded.setBacking(loop)
        commanded.apply(.setPlaying(true))
        loaded.apply(.setPlaying(true))
        let first = played(&commanded, frames: 20_000)
        #expect(first == played(&loaded, frames: 20_000))
        #expect(abs(first[16_000] - loop[16_000] * Self.gain * 0.5) < 1e-4)
    }

    /// The bounce is the pattern over its loop when it is given the loop's audio.
    @Test func theBounceHasTheLoopUnderIt() {
        let pattern = PlayPattern(tempo: 120).withBacking(.init(loop: Self.loop, volume: 1))
        let loop = wave(96_000)
        let audio = PlayBounce.render(pattern, backing: loop)
        #expect(audio.samples.count == 96_000)
        for frame in stride(from: 100, to: 96_000, by: 997) {
            #expect(abs(audio.samples[frame] - loop[frame] * Self.gain) < 1e-4)
        }
        #expect(PlayBounce.render(pattern).samples.allSatisfy { $0 == 0 })
        // A pattern that names no loop is not given one.
        #expect(PlayBounce.render(PlayPattern(tempo: 120), backing: loop).samples.allSatisfy { $0 == 0 })
    }
}
