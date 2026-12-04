import Foundation

/// What the player has corrected in a loop's analysis. The analysis applies it on every run, so it
/// holds across a new tempo reading.
public struct Corrections: Codable, Sendable, Equatable {
    /// A key as the player names it.
    public struct KeyChoice: Codable, Sendable, Equatable, Hashable {
        public let tonic: Int
        /// "major" or "minor" (soundscape's mode names).
        public let mode: String

        public init(tonic: Int, mode: String) {
            self.tonic = tonic
            self.mode = mode
        }
    }

    /// One chord the player set: the chord whose span holds `time` becomes it.
    public struct ChordFix: Codable, Sendable, Equatable {
        /// Seconds into the loop, the middle of the span that was corrected.
        public let time: Double
        /// Pitch class of the root; nil (with `quality`) for "no chord".
        public let root: Int?
        /// soundscape's quality name: "maj", "min", "7" and so on.
        public let quality: String?

        public init(time: Double, root: Int?, quality: String?) {
            self.time = time
            self.root = root
            self.quality = quality
        }
    }

    public var key: KeyChoice?
    public var chords: [ChordFix]

    public init(key: KeyChoice? = nil, chords: [ChordFix] = []) {
        self.key = key
        self.chords = chords
    }

    public var isEmpty: Bool { key == nil && chords.isEmpty }

    /// The form the analysis script takes.
    var scriptValue: [String: Any] {
        var value: [String: Any] = [
            "chords": chords.map { fix -> [String: Any] in
                ["time": fix.time, "root": fix.root.map { $0 as Any } ?? NSNull(), "quality": fix.quality.map { $0 as Any } ?? NSNull()]
            }
        ]
        if let key { value["key"] = ["tonic": key.tonic, "mode": key.mode] }
        return value
    }
}

/// A chord the player can set, named as the analysis would name it in the loop's key.
public struct ChordName: Codable, Sendable, Equatable, Identifiable {
    public let root: Int
    /// soundscape's quality name: "maj", "min", "7" and so on.
    public let quality: String
    /// "Ebm7".
    public let name: String

    public var id: String { "\(root) \(quality)" }
}

/// A key the player can choose, named as the analysis names keys.
public struct KeyName: Codable, Sendable, Equatable, Identifiable {
    public let tonic: Int
    public let mode: String
    /// "Eb major".
    public let name: String

    public var id: String { "\(tonic) \(mode)" }
    public var choice: Corrections.KeyChoice { .init(tonic: tonic, mode: mode) }
}
