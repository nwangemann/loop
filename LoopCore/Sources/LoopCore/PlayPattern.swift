import Foundation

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
    /// How often the hit plays, as passes in a hundred: 1 to 99. Nil is every pass.
    public var chance: UInt8?
    /// Times the hit sounds within its step, spread evenly: 2 to 4. Nil is once.
    public var ratchet: UInt8?

    /// The chances a hit can have short of always, and the times it can sound in its step.
    public static let chanceRange = 1...99
    public static let ratchetRange = 2...4

    public init(
        note: UInt8, velocity: UInt8 = 100, length: UInt8 = 1, offset: Int8 = 0, chance: UInt8? = nil,
        ratchet: UInt8? = nil
    ) {
        self.note = note
        self.velocity = velocity
        self.length = length
        self.offset = offset
        self.chance = chance
        self.ratchet = ratchet
    }

    /// Times the hit sounds within its step: 1 without a ratchet.
    public var sounds: Int { min(max(Int(ratchet ?? 1), 1), Self.ratchetRange.upperBound) }

    /// Whether the hit plays on a pass of the loop (0 is the first since it started). A hit
    /// with a chance plays on some passes and not others, and which is worked out from the pass
    /// and the hit's place alone: the same loop started again makes the same choices, so a
    /// render can be repeated and tested.
    public func plays(pass: Int, track: Int, step: Int) -> Bool {
        guard let chance, chance < 100 else { return true }
        // SplitMix64's finishing steps over the four numbers packed into one.
        var mixed = UInt64(truncatingIfNeeded: pass) &* 0x9E37_79B9_7F4A_7C15
        mixed ^= UInt64(truncatingIfNeeded: track) << 48 | UInt64(truncatingIfNeeded: step) << 16 | UInt64(note)
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return mixed % 100 < UInt64(chance)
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
    /// Semitones a synth layer can be moved up or down as it sounds.
    public static let transposeRange = -12...12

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
        /// The filter's recorded motion, one entry per step, most of them usually nil; nil for
        /// a layer with none. Synth only. The edits in `PlayMotion.swift` keep it in that form.
        public var motion: [Motion?]?
        /// How much of the layer goes to the echo, up to 1; nil for none.
        public var echo: Float?
        /// Semitones every note of the layer sounds above (or below) where it is written; nil
        /// for none. Synth only. The notes in the loop and on the pads stay as written, so
        /// taking it away gives the part back as it was.
        public var transpose: Int?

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

    /// What one layer plays in a scene: the part of a layer that differs between the loop's
    /// two scenes. Its sound, volume and echo are the layer's, the same in both.
    public struct Part: Sendable, Codable, Equatable {
        public var steps: [[Hit]]
        public var motion: [Motion?]?

        public init(steps: [[Hit]], motion: [Motion?]? = nil) {
            self.steps = steps
            self.motion = motion
        }
    }

    /// A recorded loop from the library that plays under the pattern. The pattern holds which
    /// loop and how loud; the audio stays in the library, and whoever plays the pattern loads it.
    public struct Backing: Sendable, Codable, Equatable {
        /// The saved loop's id in the library.
        public var loop: UUID
        /// 0 to 1.
        public var volume: Float
        public var muted: Bool
        /// Semitones the loop sounds above (or below) where it was recorded, its length
        /// unchanged; nil for none.
        public var transpose: Int?

        public init(loop: UUID, volume: Float = 0.8, muted: Bool = false, transpose: Int? = nil) {
            self.loop = loop
            self.volume = volume.isFinite ? min(max(volume, 0), 1) : 0.8
            self.muted = muted
            let range = PlayPattern.transposeRange
            self.transpose = transpose.flatMap { $0 == 0 ? nil : min(max($0, range.lowerBound), range.upperBound) }
        }
    }

    /// The format of the saved JSON; raised when a field changes meaning.
    public var version = PlayPattern.currentVersion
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
    /// The echo's and the reverb's settings; nil while they are as a new pattern has them. Set
    /// with `withEffects`, read with `fx`.
    public var effects: PlayEffects?
    /// The layers, each with the steps and motion of the scene on screen: every edit, the step
    /// editor, the motion surface and the bounce work on these and need not know of scenes.
    public var tracks: [Track]
    /// Which of the loop's two scenes `tracks` holds: 1 for B; nil for A.
    public var scene: Int?
    /// The scene that is not on screen: a part for each layer, in the layers' order. Nil while
    /// the loop has one scene. The edits in `PlayScenes.swift` keep it in step with `tracks`.
    public var other: [Part]?
    /// The recorded loop under the pattern; nil for none. While there is one, the tempo and
    /// length are the ones that make a pass of the pattern as long as the loop (`backed`).
    public var backing: Backing?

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

    /// No hits anywhere, in either scene.
    public var isEmpty: Bool {
        sceneIsEmpty && (other ?? []).allSatisfy { part in part.steps.allSatisfy(\.isEmpty) }
    }

    /// No hits in the scene on screen.
    public var sceneIsEmpty: Bool { tracks.allSatisfy { $0.hitCount == 0 } }

    public var timing: PlayTiming {
        PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing)
    }
}
