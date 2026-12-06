/// Ways of writing hits that a player did not tap one at a time: a rhythm spread evenly over a
/// bar, and small changes to what is there. Both are pure: the same question gives the same
/// answer, so they can be tested and undone like any edit.
public enum PlayGenerators {
    /// `hits` spread as evenly as they will go over `steps` (a Euclidean rhythm: 3 over 8 is
    /// x..x..x.), starting on the first step and then moved `rotation` steps later.
    public static func euclid(hits: Int, steps: Int, rotation: Int = 0) -> [Bool] {
        guard steps > 0 else { return [] }
        let hits = min(max(hits, 0), steps)
        return (0..<steps).map { step in
            let place = (((step - rotation) % steps) + steps) % steps
            return (place * hits) % steps < hits
        }
    }

    /// A layer changed a little: each hit has a chance of `amount` (0 to 1) of being played
    /// harder or softer, moved a step, dropped, or copied to another step. Only notes the layer
    /// already has are written, so a drum layer keeps its drums and a synth layer stays in key.
    /// `seed` chooses the changes; the same seed makes the same ones. With hits on the layer and
    /// an amount above 0, something always changes.
    public static func evolve(_ pattern: PlayPattern, track: Int, amount: Double, seed: UInt64) -> PlayPattern {
        guard pattern.tracks.indices.contains(track), amount > 0 else { return pattern }
        let steps = pattern.tracks[track].steps
        let all = steps.indices.flatMap { step in steps[step].map { (step: step, hit: $0) } }
        guard !all.isEmpty else { return pattern }
        var random = SplitMix(state: seed)
        var new = pattern

        /// A step, from `start` onward round the loop, where `note` is not yet and there is room.
        func free(for note: UInt8, from start: Int) -> Int? {
            (0..<steps.count).lazy.map { (start + $0) % steps.count }.first { step in
                let there = new.tracks[track].steps[step]
                return there.count < PlayPattern.slotsPerStep && !there.contains { $0.note == note }
            }
        }

        for (step, hit) in all where random.unit() < amount {
            // The hit may have gone already: another moved onto its step and pushed it out.
            guard new.hit(track: track, step: step, note: hit.note) == hit else { continue }
            switch random.unit() {
            case ..<0.4:
                let velocity = Int(hit.velocity) + Int(random.unit() * 61) - 30
                new = new.settingVelocity(velocity, track: track, step: step, note: hit.note)
            case ..<0.75:
                let to = (step + (random.unit() < 0.5 ? 1 : steps.count - 1)) % steps.count
                let there = new.tracks[track].steps[to]
                guard there.count < PlayPattern.slotsPerStep, !there.contains(where: { $0.note == hit.note })
                else { continue }
                new = new.removing(note: hit.note, track: track, step: step).adding(hit, track: track, step: to)
            case ..<0.875:
                // The last hit stays: an emptied layer has nothing left to change.
                guard new.tracks[track].hitCount > 1 else { continue }
                new = new.removing(note: hit.note, track: track, step: step)
            default:
                guard let to = free(for: hit.note, from: Int(random.unit() * Double(steps.count))) else { continue }
                new = new.adding(hit, track: track, step: to)
            }
        }
        if new == pattern {
            // Nothing was chosen, or nothing chosen could be done: copy one hit, or failing
            // that play it softer or harder.
            let (step, hit) = all[Int(random.unit() * Double(all.count))]
            if let to = free(for: hit.note, from: Int(random.unit() * Double(steps.count))) {
                new = new.adding(hit, track: track, step: to)
            } else {
                let velocity = Int(hit.velocity) > 64 ? Int(hit.velocity) - 20 : Int(hit.velocity) + 20
                new = new.settingVelocity(velocity, track: track, step: step, note: hit.note)
            }
        }
        return new
    }

    /// SplitMix64: a few lines, and the same numbers on every machine.
    private struct SplitMix {
        var state: UInt64

        /// The next number, from 0 up to but not 1.
        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            mixed ^= mixed >> 31
            return Double(mixed >> 11) / Double(1 << 53)
        }
    }
}

extension PlayPattern {
    /// One note of a layer written as a Euclidean rhythm in every bar: `hits` spread evenly over
    /// the bar's steps and moved `rotation` steps later. The note's hits on steps the rhythm
    /// leaves out go; one already on a step it keeps stays as it is. 0 hits clears the note.
    public func filling(track: Int, note: UInt8, hits: Int, rotation: Int = 0, velocity: UInt8 = 100) -> PlayPattern {
        guard tracks.indices.contains(track) else { return self }
        let rhythm = PlayGenerators.euclid(hits: hits, steps: meter.stepsPerBar, rotation: rotation)
        guard !rhythm.isEmpty else { return self }
        var pattern = self
        for step in pattern.tracks[track].steps.indices {
            let isOn = rhythm[step % rhythm.count]
            let has = pattern.tracks[track].steps[step].contains { $0.note == note }
            if isOn, !has {
                pattern = pattern.adding(Hit(note: note, velocity: velocity), track: track, step: step)
            } else if !isOn, has {
                pattern.tracks[track].steps[step].removeAll { $0.note == note }
            }
        }
        return pattern
    }

    /// How many steps of a layer's first bar hold a note: where a fill's count starts from.
    public func hitsInFirstBar(track: Int, note: UInt8) -> Int {
        guard tracks.indices.contains(track) else { return 0 }
        return tracks[track].steps.prefix(meter.stepsPerBar).filter { hits in hits.contains { $0.note == note } }.count
    }
}
