/// A scale the pads can be laid out in, as soundscape lists them: a tonic and a scale's name
/// (a mode or a pentatonic; a pattern keeps it as its `mode`), what the two are called together,
/// and the scale itself.
public struct PadKey: Sendable, Codable, Equatable, Identifiable {
    public let tonic: Int
    public let mode: String
    /// "Eb dorian".
    public let name: String
    public let intervals: [Int]
    public let names: [String]

    public var id: String { "\(tonic) \(mode)" }
    public var scale: PlayScale { PlayScale(intervals: intervals, names: names) }
}

/// The scale the synth pads play, as soundscape gives it: each degree's distance from the tonic
/// in semitones, and its note name as the key spells it. Swift only counts up it; which notes a
/// key holds, and how they are written, is soundscape's to say.
public struct PlayScale: Sendable, Codable, Equatable {
    public var intervals: [Int]
    public var names: [String]

    public init(intervals: [Int], names: [String]) {
        self.intervals = intervals
        self.names = names
    }

    /// The MIDI note of a pad: pad 0 is the tonic in `octave` (octave 4 holds middle C), and
    /// the pads climb the scale, into the next octave when it runs out. Held within MIDI's range.
    public func note(pad: Int, tonic: Int, octave: Int) -> UInt8 {
        guard !intervals.isEmpty, pad >= 0 else { return 60 }
        let note = 12 * (octave + 1) + tonic + 12 * (pad / intervals.count) + intervals[pad % intervals.count]
        return UInt8(min(max(note, 0), 127))
    }

    /// What a pad is called: its note and the octave that note is in, "C4" or "Bb2".
    public func name(pad: Int, tonic: Int, octave: Int) -> String {
        guard !names.isEmpty, names.count == intervals.count, pad >= 0 else { return "" }
        return "\(names[pad % names.count])\(Int(note(pad: pad, tonic: tonic, octave: octave)) / 12 - 1)"
    }
}
