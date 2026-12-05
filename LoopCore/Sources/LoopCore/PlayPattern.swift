/// How a bar divides: beats in the bar, and grid steps in each beat. The tempo counts the beat,
/// so 6/8 is two beats of six steps (the dotted quarter) and 7/8 is seven beats of two.
public struct Meter: Sendable, Codable, Equatable {
    public var beatsPerBar: Int
    public var stepsPerBeat: Int

    public init(beatsPerBar: Int, stepsPerBeat: Int) {
        self.beatsPerBar = beatsPerBar
        self.stepsPerBeat = stepsPerBeat
    }

    public var stepsPerBar: Int { beatsPerBar * stepsPerBeat }

    public static let fourFour = Meter(beatsPerBar: 4, stepsPerBeat: 4)
    public static let threeFour = Meter(beatsPerBar: 3, stepsPerBeat: 4)
    public static let fiveFour = Meter(beatsPerBar: 5, stepsPerBeat: 4)
    public static let sixEight = Meter(beatsPerBar: 2, stepsPerBeat: 6)
    public static let sevenEight = Meter(beatsPerBar: 7, stepsPerBeat: 2)

    /// The meters a player can choose, with the names they are written by.
    public static let named: [(name: String, meter: Meter)] = [
        ("4/4", .fourFour), ("3/4", .threeFour), ("6/8", .sixEight), ("5/4", .fiveFour), ("7/8", .sevenEight),
    ]

    /// "4/4", or "5 × 3" for a meter outside the list.
    public var name: String {
        Meter.named.first { $0.meter == self }?.name ?? "\(beatsPerBar) × \(stepsPerBeat)"
    }
}

/// One note on the grid.
public struct Hit: Sendable, Codable, Equatable {
    /// Drums: the pad, 0 to 7. Synth: the MIDI note.
    public var note: UInt8
    /// 1 to 127.
    public var velocity: UInt8
    /// Steps the note is held, at least 1. Drums ignore it.
    public var length: UInt8
    /// Reserved for timing off the grid; always 0 for now.
    public var offset: Int8

    public init(note: UInt8, velocity: UInt8 = 100, length: UInt8 = 1, offset: Int8 = 0) {
        self.note = note
        self.velocity = velocity
        self.length = length
        self.offset = offset
    }
}

/// An instrument together with the surface it is played on.
public enum Lens: String, Sendable, Codable {
    case drums
    case synth
}

/// A loop made by playing pads: its tempo, meter and length, and up to four layers of hits on
/// a grid of steps. A plain value, so it saves as JSON and an undo is a copy.
public struct PlayPattern: Sendable, Codable, Equatable {
    public static let maxSteps = 256
    public static let maxTracks = 4
    /// Hits one step of one track can hold.
    public static let slotsPerStep = 6
    public static let tempoRange = 60.0...200.0
    /// Steps an odd step can be delayed by.
    public static let swingRange = 0.0...0.4
    /// The octaves a synth layer's lowest pad can sit in.
    public static let octaveRange = 1...6

    public struct Track: Sendable, Codable, Equatable {
        public var lens: Lens
        /// Index into the lens's table of kits or patches.
        public var patch: Int
        /// The octave of the lowest pad. Synth only.
        public var octave: Int
        public var volume: Float
        /// -1 (left) to 1 (right).
        public var pan: Float
        public var muted: Bool
        /// One entry per step of the pattern, each holding at most `slotsPerStep` hits.
        public var steps: [[Hit]]

        public init(
            lens: Lens, patch: Int = 0, octave: Int = 4, volume: Float = 0.8, pan: Float = 0, muted: Bool = false,
            stepCount: Int
        ) {
            self.lens = lens
            self.patch = patch
            self.octave = octave
            self.volume = volume
            self.pan = pan
            self.muted = muted
            steps = Array(repeating: [], count: stepCount)
        }

        public var hitCount: Int { steps.reduce(0) { $0 + $1.count } }
    }

    /// The format of the saved JSON; raised when a field changes meaning.
    public var version = 1
    /// Beats a minute.
    public var tempo: Double
    public var meter: Meter
    public var bars: Int
    /// Steps each odd step is delayed by, 0 to 0.4. Used only when a beat has an even number of
    /// steps.
    public var swing: Double
    /// The key the synth pads are laid out in: the tonic's pitch class (C is 0) and the mode by
    /// soundscape's name. It places the pads; notes already in the loop stay where they are.
    public var tonic = 0
    public var mode = "major"
    public var tracks: [Track]

    /// An empty pattern with one drum layer. `bars` is cut down until the steps fit `maxSteps`.
    public init(tempo: Double = 100, meter: Meter = .fourFour, bars: Int = 1, swing: Double = 0) {
        self.tempo = min(max(tempo, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
        self.meter = meter
        self.bars = min(max(bars, 1), max(1, Self.maxSteps / max(1, meter.stepsPerBar)))
        self.swing = min(max(swing, Self.swingRange.lowerBound), Self.swingRange.upperBound)
        tracks = []
        tracks = [Track(lens: .drums, stepCount: stepCount)]
    }

    /// Steps in the whole loop.
    public var stepCount: Int { bars * meter.stepsPerBar }

    public var isEmpty: Bool { tracks.allSatisfy { $0.hitCount == 0 } }

    public var timing: PlayTiming {
        PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing)
    }
}
