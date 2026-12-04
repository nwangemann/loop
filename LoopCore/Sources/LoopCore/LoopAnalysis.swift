import Foundation

/// The music theory of a loop, as soundscape's loop analysis reports it.
public struct LoopAnalysis: Codable, Sendable, Equatable {
    public struct Key: Codable, Sendable, Equatable {
        public let tonic: Int
        public let mode: String
        /// "C major", "E♭ dorian": spelled as the key asks.
        public let name: String
        /// How clearly this key beat its closest rivals, 0–1.
        public let confidence: Double?
        /// The closest rival key.
        public let rival: Rival?

        public struct Rival: Codable, Sendable, Equatable {
            public let tonic: Int
            public let mode: String
        }
    }

    public struct Chord: Codable, Sendable, Equatable, Identifiable {
        public let start: Double
        public let end: Double
        /// Lead-sheet name, spelled as the key asks.
        public let name: String
        public let confidence: Double?

        public var id: Double { start }
    }

    public struct Numeral: Codable, Sendable, Equatable {
        public let start: Double
        public let end: Double
        public let numeral: String
    }

    /// One reading of the loop's length as a whole number of beats.
    public struct TempoCandidate: Codable, Sendable, Equatable {
        public let beats: Int
        public let bars: Int
        public let beatsPerBar: Int
        public let bpm: Double
        public let score: Double
    }

    public let keys: [Key]?
    public let chords: [Chord]?
    public let numerals: [Numeral]?
    /// Beats per minute.
    public let tempo: Double?
    public let beats: [Double]?
    public let downbeats: [Double]?
    public let beatsPerBar: Int?
    /// Every plausible reading of the loop's length, best first.
    public let tempoCandidates: [TempoCandidate]

    /// The numeral of the chord that starts at `time`, if it has one.
    public func numeral(at time: Double) -> String? {
        numerals?.first { abs($0.start - time) < 1e-6 }?.numeral
    }
}
