import Testing

@testable import LoopCore

@Suite struct RingLayoutTests {
    private let chords = ["C", "G", "Am", "F"].enumerated().map { index, name in
        LoopAnalysis.Chord(start: Double(index) * 2, end: Double(index + 1) * 2, name: name, confidence: nil, chord: nil, userSet: nil)
    }

    @Test func fourEqualChordsTakeAQuarterEach() {
        let segments = RingLayout.segments(chords: chords, length: 8)
        #expect(segments.map(\.index) == [0, 1, 2, 3])
        #expect(segments.map(\.start) == [0, 0.25, 0.5, 0.75])
        #expect(segments.map(\.end) == [0.25, 0.5, 0.75, 1])
    }

    @Test func theSoundingChordIsTheOneUnderThePosition() {
        #expect(RingLayout.sounding(chords: chords, at: 0) == 0)
        #expect(RingLayout.sounding(chords: chords, at: 7.99) == 3)
        #expect(RingLayout.sounding(chords: chords, at: 8) == nil)
    }

    @Test func noChordsGiveNothing() {
        #expect(RingLayout.segments(chords: [], length: 8).isEmpty)
        #expect(RingLayout.sounding(chords: [], at: 1) == nil)
    }
}
