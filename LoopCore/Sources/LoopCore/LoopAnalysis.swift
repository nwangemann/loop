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
        /// soundscape's judgement that the key barely beat its rival.
        public let lowConfidence: Bool?

        public struct Rival: Codable, Sendable, Equatable {
            public let tonic: Int
            public let mode: String
            /// "A minor".
            public let name: String?
            /// "A minor (the relative minor, with the same notes)".
            public let note: String?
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

        /// "120 BPM · 4 bars of 4", for a menu of readings.
        public var label: String {
            "\(Int(bpm.rounded())) BPM · \(bars) \(bars == 1 ? "bar" : "bars") of \(beatsPerBar)"
        }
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

    /// Bars a loop needs before its key is worth trusting. Measured in soundscape (ADR 0026): at
    /// 8 bars the key or a close relative is found 91% of the time.
    public static let barsThatSettleTheKey = 8

    /// The key is shown as a guess: the loop is too short to settle it, or another key fits almost
    /// as well.
    public var keyIsAGuess: Bool {
        (downbeats?.count ?? 0) < Self.barsThatSettleTheKey || keys?.first?.lowConfidence == true
    }

    /// Why the key is a guess, in a few words, or nil when it is not.
    public var keyCaveat: String? {
        if (downbeats?.count ?? 0) < Self.barsThatSettleTheKey {
            return "A guess: short loops rarely settle the key"
        }
        if keys?.first?.lowConfidence == true { return "A guess: another key fits almost as well" }
        return nil
    }

    /// The numeral of the chord that starts at `time`, if it has one.
    public func numeral(at time: Double) -> String? {
        numerals?.first { abs($0.start - time) < 1e-6 }?.numeral
    }
}
