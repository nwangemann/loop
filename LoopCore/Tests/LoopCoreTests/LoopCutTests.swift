import Foundation
import Testing

@testable import LoopCore

@Suite struct LoopCutTests {
    let rate = 48_000.0

    /// Decaying 220 Hz notes that start at the given times, over quiet noise.
    func notes(at starts: [Double], seconds: Double) -> [Float] {
        var seed: UInt32 = 7
        return (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            seed = seed &* 1_664_525 &+ 1_013_904_223
            var value = 0.002 * (Double(seed) / 4_294_967_296 - 0.5)
            if let start = starts.last(where: { $0 <= t }) {
                value += sin(2 * .pi * 220 * (t - start)) * exp(-3 * (t - start))
            }
            return Float(value)
        }
    }

    @Test func tapsMoveToTheNoteStarts() throws {
        let recording = notes(at: [1, 2, 3, 4], seconds: 5)
        // A late tap to start and an early one to end.
        let result = try #require(LoopCut().cut(recording, sampleRate: rate, from: 1.035, to: 2.96))
        #expect(abs(Double(result.start) / rate - 1) < 0.007)
        #expect(abs(Double(result.end) / rate - 3) < 0.007)
        #expect(abs(Double(result.samples.count) / rate - 2) < 0.003)
    }

    @Test func aTapWithNoNoteNearStaysPut() {
        let recording = notes(at: [1], seconds: 4)
        let cut = LoopCut()
        #expect(cut.snap(recording, sampleRate: rate, tap: 2.5) == Int(2.5 * rate))
        #expect(cut.snap([Float](repeating: 0, count: 48_000), sampleRate: rate, tap: 0.5) == 24_000)
    }

    @Test func theSeamCarriesOnWithoutAStep() throws {
        // A steady tone cut at arbitrary points: without the cross-fade the wrap would jump.
        let recording = (0..<Int(3 * rate)).map { Float(sin(2 * .pi * 97 * Double($0) / rate)) }
        var cut = LoopCut()
        cut.onsetWindow = 0
        let result = try #require(cut.cut(recording, sampleRate: rate, from: 0.5, to: 1.7031))
        let loop = result.samples
        let largestStep = zip(recording, recording.dropFirst()).map { abs($1 - $0) }.max()!
        #expect(abs(loop[0] - loop[loop.count - 1]) <= largestStep * 1.01)
        // The raw cut would have jumped by far more.
        #expect(abs(recording[result.start] - recording[result.end - 1]) > 10 * largestStep)
        // Every step inside the fade stays as smooth as the tone itself, within a small margin.
        let steps = zip(loop, loop.dropFirst()).map { abs($1 - $0) }
        #expect(steps.max()! < 2.5 * largestStep)
        #expect(loop.count == result.end - result.start)
    }

    @Test func refusesTapsWithNothingBetween() {
        let recording = [Float](repeating: 0, count: 1000)
        #expect(LoopCut().cut(recording, sampleRate: rate, from: 0.01, to: 0.01) == nil)
        #expect(LoopCut().cut(recording, sampleRate: rate, from: 0.02, to: 0.01) == nil)
    }
}

@Suite struct CaptureBufferTests {
    @Test func returnsTheStretchBetweenTwoMoments() throws {
        let buffer = CaptureBuffer(sampleRate: 1000)
        buffer.append((0..<500).map(Float.init), at: 10)
        buffer.append((500..<2000).map(Float.init), at: 10.5)
        let taken = try #require(buffer.audio(from: 10.8, to: 11.3, lead: 0.1))
        #expect(taken.samples.first == 700)
        #expect(taken.samples.last == 1299)
        #expect(abs(taken.offset - 0.1) < 1e-9)
        #expect(buffer.duration == 2)
    }

    @Test func shortensTheLeadAtTheStartOfTheRecording() throws {
        let buffer = CaptureBuffer(sampleRate: 1000)
        buffer.append((0..<1000).map(Float.init), at: 0)
        let taken = try #require(buffer.audio(from: 0.03, to: 0.5, lead: 0.1))
        #expect(taken.samples.first == 0)
        #expect(abs(taken.offset - 0.03) < 1e-9)
    }

    @Test func keepsOnlyTheRecentPast() {
        let buffer = CaptureBuffer(sampleRate: 1000, seconds: 1)
        for chunk in 0..<40 { buffer.append([Float](repeating: Float(chunk), count: 100), at: Double(chunk) / 10) }
        #expect(buffer.duration <= 1.5)
        #expect(buffer.audio(from: 0.2, to: 0.6) == nil)
        #expect(buffer.audio(from: 3.5, to: 3.9, lead: 0)?.samples.first == 35)
        #expect(buffer.audio(from: 3.5, to: 4.5) == nil)
    }
}

@Suite struct DemoSourceTests {
    /// The demo progression, cut as the app cuts it, comes out a whole number of bars long.
    @Test(arguments: [1, 2, 4]) func cutsToWholeBars(bars: Int) throws {
        let rate = 48_000.0
        let lead = 0.1
        let length = Double(bars) * DemoSource.bar
        let recording = [Float](repeating: 0, count: Int(lead * rate))
            + DemoSource.samples(seconds: length + 0.2, sampleRate: rate)
        let result = try #require(LoopCut().cut(recording, sampleRate: rate, from: lead, to: lead + length))
        #expect(abs(Double(result.start) / rate - lead) < 0.004)
        #expect(abs(Double(result.samples.count) / rate - length) < 0.002)
    }
}
