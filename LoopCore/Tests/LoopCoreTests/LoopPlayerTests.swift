import AVFAudio
import Testing

@testable import LoopCore

@Suite struct LoopPlayerTests {
    /// Rendered offline, a looping buffer comes out as the loop repeated sample for sample (at
    /// one fixed gain): no gap, no repeat and no fade at the seam.
    @Test func loopsWithoutAGap() throws {
        let rate = 44_100.0
        // A length that is no multiple of the render size, and a wave that does not repeat in it.
        let count = 10_007
        let loop = Audio(
            samples: (0..<count).map { Float(sin(Double($0) * 0.013) * 0.5 + Double($0) / Double(count) * 0.25) },
            sampleRate: rate)

        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        let player = LoopPlayer(engine: engine)
        // Attach before starting, as the app does when it first plays.
        engine.attach(player.node)
        engine.connect(player.node, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.play(loop)

        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        var rendered: [Float] = []
        while rendered.count < 3 * count + 500 {
            let status = try engine.renderOffline(4096, to: buffer)
            #expect(status == .success)
            rendered.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        }
        engine.stop()

        // The mixer applies one fixed gain (its centre pan law); apart from that the output is the
        // loop itself.
        let total = 3 * count + 500
        var cross = 0.0
        var power = 0.0
        for i in 0..<total {
            cross += Double(rendered[i] * loop.samples[i % count])
            power += Double(loop.samples[i % count] * loop.samples[i % count])
        }
        let gain = Float(cross / power)
        #expect(gain > 0.5 && gain <= 1.0001)
        var worst: Float = 0
        for i in 0..<total { worst = max(worst, abs(rendered[i] - gain * loop.samples[i % count])) }
        #expect(worst < 1e-5, "largest difference from the repeated loop: \(worst)")
    }

    /// The position follows the frames rendered, wraps at the loop's length, and is nil when
    /// nothing has played yet or the player has stopped.
    @Test func positionFollowsTheRenderedFrames() throws {
        let rate = 44_100.0
        let count = 10_007
        let loop = Audio(samples: [Float](repeating: 0.1, count: count), sampleRate: rate)

        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        let player = LoopPlayer(engine: engine)
        engine.attach(player.node)
        engine.connect(player.node, to: engine.mainMixerNode, format: format)
        try engine.start()

        #expect(player.position == nil)
        player.play(loop)
        #expect(player.position == nil)

        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        for k in 1...8 {
            _ = try engine.renderOffline(4096, to: buffer)
            let expected = Double((k * 4096) % count) / rate
            let position = try #require(player.position)
            #expect(abs(position - expected) < 1e-9, "after render \(k): \(position), expected \(expected)")
        }

        player.stop()
        #expect(player.position == nil)
        engine.stop()
    }
}
