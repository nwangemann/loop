/// Note repeat for one layer: while pads are held, the engine plays them again on a grid of
/// steps. A drum layer repeats every held pad; a synth layer plays its held notes one at a
/// time, in an order (an arpeggio).
public struct Arp: Sendable, Equatable {
    /// The order a synth layer's held notes are played in.
    public enum Mode: UInt8, Sendable, CaseIterable {
        case up
        case down
        case upDown
        case random
        case asPlayed

        public var name: String {
            switch self {
            case .up: "Up"
            case .down: "Down"
            case .upDown: "Up and down"
            case .random: "Random"
            case .asPlayed: "As played"
            }
        }
    }

    /// Steps between notes that can be chosen. A step is a sixteenth in every meter.
    public static let rates = [1, 2, 4]
    public static let octaveRange = 1...3

    public var isOn: Bool
    /// Steps between notes.
    public var rate: Int
    public var mode: Mode
    /// Octaves the arpeggio climbs through before it starts again.
    public var octaves: Int

    public init(isOn: Bool = false, rate: Int = 2, mode: Mode = .up, octaves: Int = 1) {
        self.isOn = isOn
        self.rate = min(max(rate, 1), PlayPattern.maxSteps)
        self.mode = mode
        self.octaves = min(max(octaves, Self.octaveRange.lowerBound), Self.octaveRange.upperBound)
    }

    /// "1/16", "1/8", "1/4" for the rates that have a name.
    public static func rateName(_ rate: Int) -> String {
        switch rate {
        case 1: "1/16"
        case 2: "1/8"
        case 4: "1/4"
        default: "\(rate) steps"
        }
    }

    /// The note an arpeggio plays on its `tick`th turn (counted from 0 since the first note was
    /// held), and how hard. Nil with nothing held. A pure function, so the same hold always
    /// gives the same notes; `random` is a fixed shuffle of the ticks, not chance.
    public static func next(_ held: ArpHeld, tick: Int, mode: Mode, octaves: Int) -> (note: UInt8, velocity: UInt8)? {
        let count = held.count
        guard count > 0 else { return nil }
        let total = count * min(max(octaves, 1), octaveRange.upperBound)
        let turn = max(tick, 0)
        let place: Int
        switch mode {
        case .up, .asPlayed:
            place = turn % total
        case .down:
            place = total - 1 - turn % total
        case .upDown:
            // Up to the top and back, sounding neither end twice.
            let period = max(1, 2 * total - 2)
            let within = turn % period
            place = within < total ? within : period - within
        case .random:
            // A linear congruential step scrambles the tick; its high bits choose the note.
            let mixed = UInt32(truncatingIfNeeded: turn) &* 1_664_525 &+ 1_013_904_223
            place = Int(mixed >> 16) % total
        }
        let index = mode == .asPlayed ? place % count : held.indexByPitch(place % count)
        var note = Int(held.note(index)) + 12 * (place / count)
        while note > 127 { note -= 12 }
        return (UInt8(note), held.velocity(index))
    }
}

/// The notes held on one layer for its repeat, in the order they were pressed. Eight at most,
/// packed into two integers: the engine keeps one for each layer and changes it on the audio
/// thread, where nothing may allocate.
public struct ArpHeld: Sendable, Equatable {
    public static let capacity = 8

    public private(set) var count = 0
    private var notes: UInt64 = 0
    private var velocities: UInt64 = 0
    /// Bit `n`: note `n` has not sounded since it was pressed.
    private var fresh: UInt8 = 0
    /// Bit `n`: note `n` was let go before it sounded, and goes once it has.
    private var leaving: UInt8 = 0

    public init() {}

    public func note(_ index: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: notes >> (UInt64(index) * 8))
    }

    public func velocity(_ index: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: velocities >> (UInt64(index) * 8))
    }

    /// The place of the note that is `rank`th from the lowest.
    public func indexByPitch(_ rank: Int) -> Int {
        var index = 0
        while index < count {
            let mine = note(index)
            var lower = 0
            var other = 0
            while other < count {
                if note(other) < mine { lower += 1 }
                other += 1
            }
            if lower == rank { return index }
            index += 1
        }
        return 0
    }

    /// Hold a note. One already held takes the new velocity and stays where it is; a ninth
    /// pushes out the first.
    public mutating func press(note: UInt8, velocity: UInt8) {
        var index = 0
        while index < count {
            if self.note(index) == note {
                let shift = UInt64(index) * 8
                velocities = velocities & ~(0xFF << shift) | UInt64(velocity) << shift
                leaving &= ~(1 << UInt8(index))
                return
            }
            index += 1
        }
        if count == Self.capacity { keep(0b1111_1110) }
        let shift = UInt64(count) * 8
        notes |= UInt64(note) << shift
        velocities |= UInt64(velocity) << shift
        fresh |= 1 << UInt8(count)
        count += 1
    }

    /// Let a note go. One that has not sounded yet stays until it has, so a short tap between
    /// two steps is still heard once.
    public mutating func release(note: UInt8) {
        var index = 0
        while index < count {
            if self.note(index) == note {
                let bit: UInt8 = 1 << UInt8(index)
                if fresh & bit != 0 { leaving |= bit } else { keep(~bit) }
                return
            }
            index += 1
        }
    }

    /// The held notes have just been played: those let go meanwhile leave now.
    public mutating func sounded() {
        fresh = 0
        if leaving != 0 { keep(~leaving) }
    }

    /// Keep only the notes whose bit is set in `mask`, closing the gaps.
    private mutating func keep(_ mask: UInt8) {
        var kept = ArpHeld()
        var index = 0
        while index < count {
            let bit: UInt8 = 1 << UInt8(index)
            if mask & bit != 0 {
                let shift = UInt64(kept.count) * 8
                kept.notes |= UInt64(note(index)) << shift
                kept.velocities |= UInt64(velocity(index)) << shift
                if fresh & bit != 0 { kept.fresh |= 1 << UInt8(kept.count) }
                if leaving & bit != 0 { kept.leaving |= 1 << UInt8(kept.count) }
                kept.count += 1
            }
            index += 1
        }
        self = kept
    }
}

/// A note the engine played by itself (a repeat), and the step it played it on. The main thread
/// collects these to write them into the pattern when the player is recording.
public struct PlayGenerated: Sendable, Equatable {
    public var track: UInt8
    public var step: UInt16
    public var hit: Hit

    public init(track: UInt8, step: UInt16, hit: Hit) {
        self.track = track
        self.step = step
        self.hit = hit
    }
}
