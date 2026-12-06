import Foundation

/// A pattern as it is kept on disk: JSON, read back with care, since a file can be damaged or
/// come from another version of the app.
extension PlayPattern {
    /// 2 gave a hit its `chance` and `ratchet`, 3 gave a layer its `motion`, 4 gave a layer
    /// its `echo` and the pattern its `effects`, and 5 gave the pattern a second scene (`scene`
    /// and `other`), and 6 gave a synth layer its `transpose` (and `mode` the names of scales
    /// that are not major or minor), and 7 gave the pattern its `backing` (and a tempo
    /// that need not be a whole number). A pattern from an earlier version has none of those
    /// keys, reads as it always played, and is written back as version 7.
    public static let currentVersion = 7

    public enum SavingError: Error, Equatable {
        /// Written by a later version of the app, in a format this one does not know.
        case newerVersion(Int)
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// The pattern in `data`, made whole (`validated`). Throws when it is not a pattern, or is
    /// one from a later format.
    public static func decoded(from data: Data) throws -> PlayPattern {
        let pattern = try JSONDecoder().decode(PlayPattern.self, from: data)
        guard pattern.version <= currentVersion else { throw SavingError.newerVersion(pattern.version) }
        return pattern.validated()
    }

    /// The pattern with everything the engine counts on made true: settings within their
    /// ranges, at least one and at most `maxTracks` layers, every layer with exactly one entry
    /// per step and no step over `slotsPerStep` hits, every hit a note the layer can play, with a chance and a ratchet
    /// inside their ranges or none, and motion only on a synth layer, a point or none for each step, and the echo and reverb within their ranges.
    /// A second scene is kept only when it has a part for every layer, each made whole in the
    /// same way; without one the scene on screen is A.
    public func validated() -> PlayPattern {
        var pattern = PlayPattern(tempo: tempo.isFinite ? tempo : 100, meter: Self.usable(meter), bars: bars,
                                  swing: swing.isFinite ? swing : 0)
        pattern.tonic = ((tonic % 12) + 12) % 12
        pattern.mode = mode
        // Decoding does not pass through `PlayEffects.init`, which holds each to its range.
        pattern = pattern.withEffects(fx)
        // Decoding does not pass through `Backing.init` either.
        pattern.backing = backing.map { Backing(loop: $0.loop, volume: $0.volume, muted: $0.muted, transpose: $0.transpose) }
        let count = pattern.stepCount
        var kept: [Track] = []
        for source in tracks.prefix(Self.maxTracks) {
            var track = Track(lens: source.lens, stepCount: count)
            track.muted = source.muted
            let patches = source.lens == .synth ? SynthPatch.all.count : DrumKit.all.count
            track.patch = min(max(source.patch, 0), patches - 1)
            track.octave = min(max(source.octave, Self.octaveRange.lowerBound), Self.octaveRange.upperBound)
            track.volume = source.volume.isFinite ? min(max(source.volume, 0), 1) : 0.8
            track.pan = source.pan.isFinite ? min(max(source.pan, -1), 1) : 0
            track.echo = source.echo.flatMap { $0 > 0 ? min($0, 1) : nil }
            track.transpose = Self.usable(transpose: source.transpose, lens: source.lens)
            let part = Self.whole(Part(steps: source.steps, motion: source.motion), lens: source.lens, count: count)
            track.steps = part.steps
            track.motion = part.motion
            kept.append(track)
        }
        if !kept.isEmpty {
            pattern.tracks = kept
            if let other, other.count == tracks.count {
                pattern.other = zip(other, kept).map { Self.whole($0, lens: $1.lens, count: count) }
                pattern.scene = scene == 1 ? 1 : nil
            }
        }
        return pattern
    }

    /// A layer's steps and motion made whole for a loop of `count` steps: one entry per step,
    /// no step over `slotsPerStep` hits, every hit one the lens can play.
    private static func whole(_ part: Part, lens: Lens, count: Int) -> Part {
        var steps = [[Hit]](repeating: [], count: count)
        for (step, hits) in part.steps.prefix(count).enumerated() {
            steps[step] = hits.suffix(slotsPerStep).compactMap { hit in
                guard lens == .synth ? hit.note <= 127 : hit.note < 8 else { return nil }
                var hit = hit
                hit.velocity = min(max(hit.velocity, 1), 127)
                hit.length = UInt8(min(max(Int(hit.length), 1), min(count, 255)))
                hit.offset = 0
                hit.chance = hit.chance.flatMap { $0 >= 100 ? nil : max($0, UInt8(Hit.chanceRange.lowerBound)) }
                hit.ratchet = hit.ratchet.flatMap {
                    $0 < Hit.ratchetRange.lowerBound ? nil : min($0, UInt8(Hit.ratchetRange.upperBound))
                }
                return hit
            }
        }
        var motion: [Motion?]?
        if lens == .synth, let lane = part.motion {
            // Decoding does not pass through `Motion.init`, so each point is made again.
            var whole = lane.prefix(count).map { $0.map { Motion(cutoff: $0.cutoff, resonance: $0.resonance) } }
            whole += Array(repeating: nil, count: count - whole.count)
            motion = whole.contains { $0 != nil } ? whole : nil
        }
        return Part(steps: steps, motion: motion)
    }

    /// A meter with at least one beat and one step, and a bar that fits the grid.
    private static func usable(_ meter: Meter) -> Meter {
        guard meter.beatsPerBar >= 1, meter.stepsPerBeat >= 1, meter.stepsPerBar <= maxSteps else { return .fourFour }
        return meter
    }
}
