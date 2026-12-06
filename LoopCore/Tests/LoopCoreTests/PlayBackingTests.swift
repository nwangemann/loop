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
}
