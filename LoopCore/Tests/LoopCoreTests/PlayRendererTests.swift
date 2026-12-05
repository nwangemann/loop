import AVFAudio
import Foundation
import Testing

@testable import LoopCore

/// The next `frames` of a renderer, `block` frames at a time, each render stamped with the
/// host time its first frame would have at 48 kHz from `start`.
private func render(
    _ renderer: PlayRenderer, frames: Int, block: Int = 512, start: Double = 0
) -> (left: [Float], right: [Float]) {
    var left = [Float](repeating: 0, count: frames)
    var right = [Float](repeating: 0, count: frames)
    left.withUnsafeMutableBufferPointer { left in
        right.withUnsafeMutableBufferPointer { right in
            var done = 0
            while done < frames {
                let count = min(block, frames - done)
                renderer.render(
                    left: UnsafeMutableBufferPointer(rebasing: left[done..<done + count]),
                    right: UnsafeMutableBufferPointer(rebasing: right[done..<done + count]),
                    hostSeconds: start + Double(done) / PlayTiming.sampleRate)
                done += count
            }
        }
    }
    return (left, right)
}

/// A bar at 120 with drums on most steps.
private func busy(tracks: Int = 1) -> PlayPattern {
    var pattern = PlayPattern(tempo: 120)
    for _ in 1..<tracks {
        pattern.tracks.append(PlayPattern.Track(lens: .drums, stepCount: pattern.stepCount))
    }
    for track in pattern.tracks.indices {
        for step in 0..<16 {
            pattern.tracks[track].steps[step] = [Hit(note: 2)]
            if step.isMultiple(of: 4) { pattern.tracks[track].steps[step].append(Hit(note: 0)) }
            if step % 8 == 4 { pattern.tracks[track].steps[step].append(Hit(note: 1)) }
            if step % 4 == 2 { pattern.tracks[track].steps[step].append(Hit(note: 3)) }
            if step == 14 { pattern.tracks[track].steps[step] += [Hit(note: 4), Hit(note: 5), Hit(note: 7)] }
        }
    }
    return pattern
}

@Suite struct PlayRendererTests {
    @Test func rendersWhatTheEngineRenders() {
        let renderer = PlayRenderer(pattern: busy())
        renderer.send(.setPlaying(true))
        var engine = PlayEngine(pattern: busy())
        engine.apply(.setPlaying(true))
        let want = LoopCoreTests.render(&engine, frames: 100_000, block: 512)
        let got = render(renderer, frames: 100_000, block: 512)
        #expect(got.left == want.left)
        #expect(got.right == want.right)
    }

    /// Commands queued before a render are heard from its first frame, in the order sent.
    @Test func commandsTakeEffectInTheNextRender() {
        let renderer = PlayRenderer(pattern: PlayPattern(tempo: 120))
        #expect(render(renderer, frames: 512).left.allSatisfy { $0 == 0 })
        renderer.send(.noteOn(track: 0, note: 2, velocity: 100))
        renderer.send(.addHit(track: 0, step: 0, hit: Hit(note: 2), live: true))
        renderer.send(.setPlaying(true))
        let out = render(renderer, frames: 96_000 * 2)
        // The tap at once and once only, then the step on the second pass.
        #expect(onsets(out.left) == [0, 96_000])
    }

    @Test func aFullQueueRefusesAndRecovers() {
        let renderer = PlayRenderer()
        for _ in 0..<PlayRenderer.queueCapacity {
            #expect(renderer.send(.setMetronome(true)))
        }
        #expect(!renderer.send(.setPlaying(true)))
        _ = render(renderer, frames: 64)
        #expect(!renderer.clock().isPlaying)
        #expect(renderer.send(.setPlaying(true)))
        _ = render(renderer, frames: 64)
        _ = render(renderer, frames: 64)
        #expect(renderer.clock().isPlaying)
    }

    /// The clock is the engine's place at the first frame of the latest render.
    @Test func theClockFollowsTheRenders() {
        let renderer = PlayRenderer(pattern: PlayPattern(tempo: 120))
        #expect(renderer.clock() == PlayClock())
        renderer.send(.setPlaying(true))
        _ = render(renderer, frames: 1024, block: 512, start: 10)
        var clock = renderer.clock()
        #expect(clock.isPlaying)
        #expect(clock.frame == 512)
        #expect(abs(clock.hostSeconds - (10 + 512 / 48_000.0)) < 1e-12)
        #expect(clock.loopFrames == 96_000)
        #expect(clock.framesPerStep == 6000)

        // 97 024 frames in all; the last render is the 256 left over, from 96 768.
        _ = render(renderer, frames: 96_000, block: 512, start: 10 + 1024 / 48_000.0)
        clock = renderer.clock()
        #expect(clock.loopCount == 1)
        #expect(clock.frame == 768)
    }

    @Test func loadingReplacesThePatternBetweenRenders() {
        let renderer = PlayRenderer(pattern: PlayPattern(tempo: 120))
        renderer.send(.setPlaying(true))
        #expect(render(renderer, frames: 96_000).left.allSatisfy { $0 == 0 })
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks[0].steps[4] = [Hit(note: 2)]
        renderer.load(pattern)
        #expect(onsets(render(renderer, frames: 96_000).left) == [24_000])
    }

    /// Through a real audio engine, rendered offline, the node gives the engine's own samples
    /// (times the mixer's one fixed gain).
    @Test func theSourceNodePlaysTheEngine() throws {
        let renderer = PlayRenderer(pattern: busy())
        renderer.send(.setPlaying(true))
        var reference = PlayEngine(pattern: busy())
        reference.apply(.setPlaying(true))

        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: PlayRenderer.format, maximumFrameCount: 4096)
        let node = renderer.sourceNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: PlayRenderer.format)
        try engine.start()

        let total = 96_000
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        var left: [Float] = []
        var right: [Float] = []
        while left.count < total {
            #expect(try engine.renderOffline(AVAudioFrameCount(min(4096, total - left.count)), to: buffer) == .success)
            let count = Int(buffer.frameLength)
            left.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: count))
            right.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![1], count: count))
        }
        engine.stop()

        let want = LoopCoreTests.render(&reference, frames: total).left
        var cross = 0.0
        var power = 0.0
        for index in 0..<total {
            cross += Double(left[index] * want[index])
            power += Double(want[index] * want[index])
        }
        let gain = Float(cross / power)
        #expect(gain > 0.5 && gain <= 1.0001)
        var worst: Float = 0
        for index in 0..<total { worst = max(worst, abs(left[index] - gain * want[index])) }
        #expect(worst < 1e-5, "largest difference from the engine: \(worst)")
        #expect(left == right)
    }

    /// The budget that decides whether per-sample Swift is fast enough. Ten seconds of four
    /// busy layers (about twenty voices sounding throughout) must take well under ten to render:
    /// under one in an optimised build, and under three in an unoptimised one, which the app's
    /// debug builds are. Measured as this thread's processor time, so that other tests running
    /// at the same moment do not count against it.
    @Test func tenSecondsOfFourBusyLayersRenderWithRoomToSpare() {
        let renderer = PlayRenderer(pattern: busy(tracks: 4))
        renderer.send(.setMetronome(true))
        measure(renderer, "four busy drum layers")
    }

    /// The same budget for the heaviest pattern there can be: busy drums, and three synth
    /// layers that each keep all six voices sounding (the Lead, which runs two oscillators).
    @Test func tenSecondsOfDrumsAndEighteenSynthVoicesRenderWithRoomToSpare() {
        var pattern = busy()
        for _ in 0..<3 {
            var layer = PlayPattern.Track(lens: .synth, patch: 2, volume: 0.5, stepCount: pattern.stepCount)
            for step in stride(from: 0, to: 16, by: 4) {
                layer.steps[step] = [48, 52, 55, 60, 64, 67].map { Hit(note: $0, length: 4) }
            }
            pattern.tracks.append(layer)
        }
        measure(PlayRenderer(pattern: pattern), "drums and eighteen synth voices")
    }

    private func measure(_ renderer: PlayRenderer, _ what: String) {
        renderer.send(.setPlaying(true))
        var left = [Float](repeating: 0, count: 256)
        var right = left
        var peak: Float = 0
        let start = threadSeconds()
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in
                for block in 0..<480_000 / 256 {
                    renderer.render(left: left, right: right, hostSeconds: Double(block) * 256 / 48_000)
                    peak = max(peak, abs(left[0]))
                }
            }
        }
        let taken = threadSeconds() - start
        #if DEBUG
        let budget = 3.0
        #else
        let budget = 1.0
        #endif
        print("10 s of \(what) rendered in \(taken) seconds of processor time")
        #expect(peak > 0.1)
        #expect(taken < budget)
    }

    private func threadSeconds() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }
}

@Suite struct PlayClockTests {
    private var clock: PlayClock {
        var clock = PlayClock()
        clock.hostSeconds = 100
        clock.frame = 90_000
        clock.loopFrames = 96_000
        clock.framesPerStep = 6000
        clock.isPlaying = true
        return clock
    }

    @Test func whatIsHeardLagsTheRenderByTheOutputLatency() {
        #expect(clock.heardFrame(at: 100, outputLatency: 0) == 90_000)
        #expect(abs(clock.heardFrame(at: 100, outputLatency: 0.01) - 89_520) < 1e-6)
        #expect(abs(clock.heardFrame(at: 100.05, outputLatency: 0.01) - 91_920) < 1e-6)
    }

    @Test func itWrapsAtBothEnds() {
        // 0.2 s on is 9 600 frames: past the end by 3 600.
        #expect(abs(clock.heardFrame(at: 100.2, outputLatency: 0) - 3600) < 1e-6)
        // Several loops on.
        #expect(abs(clock.heardFrame(at: 100.2 + 6, outputLatency: 0) - 3600) < 1e-5)
        // Before the loop's start: a long latency just after the loop began.
        var early = clock
        early.frame = 100
        #expect(abs(early.heardFrame(at: 100, outputLatency: 0.2) - (96_000 - 9500)) < 1e-6)
    }

    @Test func stoppedIsTheTop() {
        var stopped = clock
        stopped.isPlaying = false
        #expect(stopped.heardFrame(at: 123, outputLatency: 0.01) == 0)
    }
}
