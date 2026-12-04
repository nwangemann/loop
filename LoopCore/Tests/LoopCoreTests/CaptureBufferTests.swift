import Testing

@testable import LoopCore

@Suite struct CaptureBufferTests {
    /// 0, 1, 2, … as samples, so a read shows exactly which samples came back.
    private func ramp(_ range: Range<Int>) -> [Float] { range.map(Float.init) }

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
        #expect(buffer.duration == 1)
        #expect(buffer.audio(from: 0.2, to: 0.6) == nil)
        #expect(buffer.audio(from: 3.5, to: 3.9, lead: 0)?.samples.first == 35)
        #expect(buffer.audio(from: 3.5, to: 4.5) == nil)
    }

    @Test func returnsTheStretchBetweenTwoMomentsWithItsLead() throws {
        let buffer = CaptureBuffer(sampleRate: 10, seconds: 10)
        buffer.append(ramp(0..<50), at: 100)
        let (samples, offset) = try #require(buffer.audio(from: 102, to: 104, lead: 0.5))
        #expect(samples == ramp(15..<40))
        #expect(offset == 0.5)
    }

    @Test func chunksFollowOnFromTheFirstChunksClock() throws {
        let buffer = CaptureBuffer(sampleRate: 10, seconds: 10)
        // Later chunks' own times are ignored: the buffer assumes no gaps.
        buffer.append(ramp(0..<7), at: 5)
        buffer.append(ramp(7..<20), at: 999)
        let (samples, _) = try #require(buffer.audio(from: 5.5, to: 6.5, lead: 0))
        #expect(samples == ramp(5..<15))
    }

    @Test func keepsOnlyTheNewestAudioAndReadsAcrossTheWrap() throws {
        let buffer = CaptureBuffer(sampleRate: 10, seconds: 3)  // 30 samples
        for start in stride(from: 0, to: 70, by: 7) {
            buffer.append(ramp(start..<(start + 7)), at: 0)
        }
        #expect(buffer.duration == 3)
        // 70 samples written: 40..<70 are held, and the ring wraps inside them.
        let (samples, _) = try #require(buffer.audio(from: 4, to: 7, lead: 0))
        #expect(samples == ramp(40..<70))
        #expect(buffer.audio(from: 3.9, to: 5, lead: 0) == nil)
    }

    @Test func aChunkLongerThanTheRingKeepsItsNewestSamples() throws {
        let buffer = CaptureBuffer(sampleRate: 10, seconds: 2)  // 20 samples
        buffer.append(ramp(0..<3), at: 0)
        buffer.append(ramp(3..<50), at: 0)
        let (samples, _) = try #require(buffer.audio(from: 3, to: 5, lead: 0))
        #expect(samples == ramp(30..<50))
    }

    @Test func isEmptyBeforeTheFirstChunkAndAfterClearing() {
        let buffer = CaptureBuffer(sampleRate: 10, seconds: 10)
        #expect(buffer.audio(from: 0, to: 1) == nil)
        buffer.append(ramp(0..<20), at: 0)
        #expect(buffer.audio(from: 2, to: 2.5) == nil)  // not recorded yet
        buffer.clear()
        #expect(buffer.duration == 0)
        #expect(buffer.audio(from: 0, to: 1) == nil)
    }
}
