import Foundation

/// A loop's analysis as soundscape's ground truth for a labelled recording (`GroundTruth` in
/// soundscape's `src/testset/score.ts`). Shared beside the loop's WAV, a loop the player has
/// checked or corrected can be scored in soundscape like any labelled recording. The analysis
/// script builds it; the app only names it.
public struct LoopLabels: Codable, Sendable, Equatable {
    public struct Key: Codable, Sendable, Equatable {
        public let start: Double
        public let end: Double
        /// "Bb major", as soundscape writes keys in ground truth.
        public let name: String
        public let tonic: Int
        public let mode: String
    }

    public struct Chord: Codable, Sendable, Equatable {
        public let start: Double
        public let end: Double
        /// Harte label, "D:7".
        public let label: String
        public let root: Int
        public let quality: String
        public let numeral: String
        public let key: String
    }

    public var id: String
    public var title: String
    public let style: String
    public let bpm: Double
    public let beatsPerBar: Int
    public let beatAudible: Bool
    public let duration: Double
    public let beats: [Double]
    public let downbeats: [Double]
    public let keys: [Key]
    public let chords: [Chord]

    /// The labels under `name`, as JSON.
    public func json(named name: String) throws -> Data {
        var named = self
        named.id = name
        named.title = name
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(named)
    }
}
