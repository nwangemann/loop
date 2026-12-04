/// Where each chord sits on a ring that stands for the whole loop.
public enum RingLayout {
    public struct Segment: Sendable, Equatable {
        /// The chord's index in the analysis.
        public let index: Int
        /// Fractions of the loop, 0 to 1.
        public let start: Double
        public let end: Double
    }

    /// One segment per chord, as fractions of a loop `length` seconds long.
    public static func segments(chords: [LoopAnalysis.Chord], length: Double) -> [Segment] {
        guard length > 0 else { return [] }
        return chords.enumerated().map { index, chord in
            Segment(
                index: index,
                start: min(max(chord.start / length, 0), 1),
                end: min(max(chord.end / length, 0), 1))
        }
    }

    /// The index of the chord sounding at `position` seconds, or nil between or after chords.
    public static func sounding(chords: [LoopAnalysis.Chord], at position: Double) -> Int? {
        chords.firstIndex { $0.start <= position && position < $0.end }
    }
}
