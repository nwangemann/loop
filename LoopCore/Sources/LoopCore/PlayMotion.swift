/// Where a synth layer's filter has been moved to, away from its patch: one point on the motion
/// surface. The point at rest, `.rest`, is the patch as it was made.
public struct Motion: Sendable, Codable, Equatable {
    /// The cutoff, from -1 (`cutoffOctaves` below the patch's own) to 1 (as far above).
    public var cutoff: Float
    /// The resonance, from 0 (the patch's own) to 1 (`resonanceOctaves` doublings of it).
    public var resonance: Float

    public init(cutoff: Float, resonance: Float) {
        self.cutoff = cutoff.isFinite ? min(max(cutoff, -1), 1) : 0
        self.resonance = resonance.isFinite ? min(max(resonance, 0), 1) : 0
    }

    public static let rest = Motion(cutoff: 0, resonance: 0)
    /// Octaves the cutoff moves at either end of its range.
    public static let cutoffOctaves = 3.0
    /// Doublings of the patch's resonance at the top of its range, and the most it may reach.
    public static let resonanceOctaves = 3.0
    public static let maxQ = 10.0
}

/// A layer's motion over the frames of one render: a line from one recorded point towards the
/// next. A voice is given the line and how far along it the render starts, not the value there,
/// so the same frame gets the same value however the render is cut into pieces.
public struct MotionRamp: Sendable, Equatable {
    /// The values where the line starts, and what they gain each frame.
    public var cutoff = 0.0
    public var resonance = 0.0
    public var cutoffStep = 0.0
    public var resonanceStep = 0.0
    /// Frames from the line's start to the first frame of the render.
    public var offset = 0

    public init(cutoff: Double = 0, resonance: Double = 0, cutoffStep: Double = 0, resonanceStep: Double = 0, offset: Int = 0) {
        self.cutoff = cutoff
        self.resonance = resonance
        self.cutoffStep = cutoffStep
        self.resonanceStep = resonanceStep
        self.offset = offset
    }

    /// A point held still.
    public init(_ motion: Motion) {
        cutoff = Double(motion.cutoff)
        resonance = Double(motion.resonance)
    }

    public static let rest = MotionRamp()

    /// The point reached `frames` into the render.
    public func motion(after frames: Int = 0) -> Motion {
        let at = Double(offset + frames)
        return Motion(cutoff: Float(cutoff + cutoffStep * at), resonance: Float(resonance + resonanceStep * at))
    }
}

/// A layer's recorded motion: a point on some steps and none on others. Between two steps that
/// have one, the filter moves in a straight line from the first to the second, round the loop's
/// end to its start.
extension PlayPattern {
    /// A layer has motion recorded.
    public func hasMotion(track: Int) -> Bool {
        tracks.indices.contains(track) && tracks[track].motion != nil
    }

    /// Steps of a layer that have a point of motion.
    public func motionCount(track: Int) -> Int {
        guard tracks.indices.contains(track), let lane = tracks[track].motion else { return 0 }
        return lane.reduce(0) { $1 == nil ? $0 : $0 + 1 }
    }

    /// The point recorded on a step, if there is one.
    public func motion(track: Int, step: Int) -> Motion? {
        guard tracks.indices.contains(track), let lane = tracks[track].motion, lane.indices.contains(step) else {
            return nil
        }
        return lane[step]
    }

    /// Put a point on each of `steps` of a synth layer, or with nil take the points there away.
    /// A layer left with no points has no motion at all, so two patterns that sound alike are
    /// equal. Drum layers have no motion, and steps outside the pattern are passed over.
    public func settingMotion(_ motion: Motion?, track: Int, steps: some Sequence<Int>) -> PlayPattern {
        guard tracks.indices.contains(track), tracks[track].lens == .synth else { return self }
        var lane = tracks[track].motion ?? Array(repeating: nil, count: stepCount)
        for step in steps where lane.indices.contains(step) { lane[step] = motion }
        var pattern = self
        pattern.tracks[track].motion = lane.contains { $0 != nil } ? lane : nil
        return pattern
    }

    public func settingMotion(_ motion: Motion?, track: Int, step: Int) -> PlayPattern {
        settingMotion(motion, track: track, steps: CollectionOfOne(step))
    }

    /// Take a layer's motion away; its notes stay.
    public func clearingMotion(track: Int) -> PlayPattern {
        guard hasMotion(track: track) else { return self }
        var pattern = self
        pattern.tracks[track].motion = nil
        return pattern
    }

    /// Where a layer's filter is at a frame of the loop, by the rule the engine plays by, or nil
    /// for a layer with no motion. For the screen; the engine works from its own copy.
    public func motion(track: Int, frame: Double) -> Motion? {
        guard tracks.indices.contains(track), let lane = tracks[track].motion, lane.count == stepCount, stepCount > 0
        else { return nil }
        let timing = timing
        // The last step to have fired by this frame.
        var current = min(max(Int(frame / timing.framesPerStep), 0), stepCount - 1)
        if Double(timing.triggerFrame(current)) > frame, current > 0 { current -= 1 }
        // The point behind and the point ahead, each looked for once round the loop.
        var behind = current
        var ahead = current
        var found = false
        for back in 0..<stepCount {
            let step = (current - back + stepCount) % stepCount
            if lane[step] != nil {
                behind = step
                found = true
                break
            }
        }
        guard found, let from = lane[behind] else { return nil }
        for forward in 1...stepCount {
            let step = (current + forward) % stepCount
            if lane[step] != nil {
                ahead = step
                break
            }
        }
        guard let to = lane[ahead] else { return from }
        var start = timing.triggerFrame(behind)
        var end = timing.triggerFrame(ahead)
        if behind > current { start -= timing.loopFrames }
        if ahead <= current { end += timing.loopFrames }
        let ramp = Self.ramp(from: from, to: to, start: start, end: end, frame: Int(frame))
        return ramp.motion()
    }

    /// The line from one point to the next, as seen from `frame`.
    static func ramp(from: Motion, to: Motion, start: Int, end: Int, frame: Int) -> MotionRamp {
        let span = Double(max(end - start, 1))
        return MotionRamp(
            cutoff: Double(from.cutoff), resonance: Double(from.resonance),
            cutoffStep: Double(to.cutoff - from.cutoff) / span,
            resonanceStep: Double(to.resonance - from.resonance) / span, offset: frame - start)
    }
}
