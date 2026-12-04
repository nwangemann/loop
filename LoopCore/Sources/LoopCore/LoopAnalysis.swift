import Foundation

/// The music theory of a loop, as soundscape's loop analysis reports it.
public struct LoopAnalysis: Codable, Sendable, Equatable {
    public struct Key: Codable, Sendable, Equatable {
        public let tonic: Int
        public let mode: String
        /// "C major", "Eb dorian": spelled as the key asks.
        public let name: String
        /// How clearly this key beat its closest rivals, 0–1.
        public let confidence: Double?
        /// The closest rival key.
        public let rival: Rival?
        /// soundscape's judgement that the key barely beat its rival.
        public let lowConfidence: Bool?
        /// The player set this key.
        public let userSet: Bool?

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
        /// Root and quality, nil for "no chord".
        public let chord: Value?
        /// The player set this chord.
        public let userSet: Bool?

        public var id: Double { start }

        public struct Value: Codable, Sendable, Equatable {
            public let root: Int
            /// soundscape's quality name: "maj", "min", "7" and so on.
            public let quality: String

            public init(root: Int, quality: String) {
                self.root = root
                self.quality = quality
            }
        }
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

    /// What soundscape has to say about the loop: the key, and each chord from outside it.
    public struct Explanation: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        /// "key", "borrowed", "secondary", "chromatic", "mode".
        public let kind: String
        /// "iv borrowed from C minor".
        public let title: String
        public let text: String
        /// Indexes into `chords` of every place it applies.
        public let chords: [Int]
        /// soundscape is not sure of it.
        public let tentative: Bool
        /// The longer lesson behind it, when soundscape has one.
        public let card: Card?
    }

    /// A short lesson on one idea, with an example progression.
    public struct Card: Codable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let paragraphs: [String]
        public let caption: String
        public let example: [ExampleChord]
    }

    public struct ExampleChord: Codable, Sendable, Equatable {
        public let numeral: String
        public let name: String
        public let beats: Double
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
    public let explanations: [Explanation]?
    /// A neighbour key the player's corrected chords fit better than the key shown; it takes at
    /// least two corrected chords.
    public let keySuggestion: KeyName?
    /// The analysis as soundscape's ground truth, for sharing beside the loop's audio.
    public let truth: LoopLabels?

    /// Bars a loop needs before its key is worth trusting. Measured in soundscape (its ADR 0026, not one of this repository's): at
    /// 8 bars the key or a close relative is found 91% of the time.
    public static let barsThatSettleTheKey = 8

    /// The key is shown as a guess: the loop is too short to settle it, or another key fits almost
    /// as well.
    public var keyIsAGuess: Bool {
        if keySetByPlayer { return false }
        return (downbeats?.count ?? 0) < Self.barsThatSettleTheKey || keys?.first?.lowConfidence == true
    }

    /// The most beats the app asks the analysis to read a loop as.
    public static let maxBeats = 128

    /// The beat count the loop would be read as at `factor` times its beats (0.5 for half time, 2
    /// for double time), or nil when that is not a whole count from 1 to `maxBeats`: half time on
    /// an odd count, or double time past the limit.
    public func beatCount(scaledBy factor: Double) -> Int? {
        guard let count = beats?.count, count > 0 else { return nil }
        let scaled = Double(count) * factor
        guard scaled == scaled.rounded(), scaled >= 1, scaled <= Double(Self.maxBeats) else { return nil }
        return Int(scaled)
    }

    /// The player chose the key.
    public var keySetByPlayer: Bool { keys?.first?.userSet == true }

    /// Why the key is a guess, in a few words, or nil when it is not.
    public var keyCaveat: String? {
        if keySetByPlayer { return nil }
        if (downbeats?.count ?? 0) < Self.barsThatSettleTheKey {
            return "A guess: short loops rarely settle the key"
        }
        if keys?.first?.lowConfidence == true { return "A guess: another key fits almost as well" }
        return nil
    }

    /// What explains the chord at `index`, when it comes from outside the key.
    public func explanation(forChord index: Int) -> Explanation? {
        explanations?.first { $0.kind != "key" && $0.chords.contains(index) }
    }

    /// What soundscape says about the key.
    public var keyExplanation: Explanation? {
        explanations?.first { $0.kind == "key" }
    }

    /// The numeral sounding at `time`, if there is one. Equal chords side by side share one
    /// numeral (a corrected chord can equal its neighbour), so look it up by time, not by start.
    public func numeral(at time: Double) -> String? {
        numerals?.first { $0.start - 1e-6 <= time && time < $0.end - 1e-6 }?.numeral
    }
}
