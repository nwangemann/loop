import Foundation

/// Edits to a pattern. Each returns a new pattern and leaves the old one as it was, so the old
/// one is the undo. An edit that names a track or step the pattern does not have changes nothing.
extension PlayPattern {
    /// Commands one edit may become before it is sent as a whole pattern instead.
    public static let maxCommands = 256

    private func has(track: Int, step: Int) -> Bool {
        tracks.indices.contains(track) && tracks[track].steps.indices.contains(step)
    }

    /// Put a hit on a step, by the rule the engine uses: in place of a hit with the same note,
    /// else at the end, pushing out the step's oldest once it holds `slotsPerStep`.
    public func adding(_ hit: Hit, track: Int, step: Int) -> PlayPattern {
        guard has(track: track, step: step) else { return self }
        var pattern = self
        var hits = pattern.tracks[track].steps[step]
        if let same = hits.firstIndex(where: { $0.note == hit.note }) {
            hits[same] = hit
        } else {
            if hits.count >= Self.slotsPerStep { hits.removeFirst(hits.count - Self.slotsPerStep + 1) }
            hits.append(hit)
        }
        pattern.tracks[track].steps[step] = hits
        return pattern
    }

    public func removing(note: UInt8, track: Int, step: Int) -> PlayPattern {
        guard has(track: track, step: step) else { return self }
        var pattern = self
        pattern.tracks[track].steps[step].removeAll { $0.note == note }
        return pattern
    }

    /// Empty a layer: its notes and its motion.
    public func clearing(track: Int) -> PlayPattern {
        guard tracks.indices.contains(track) else { return self }
        var pattern = self
        pattern.tracks[track].steps = Array(repeating: [], count: stepCount)
        pattern.tracks[track].motion = nil
        return pattern
    }

    /// The hit with this note on a step, if there is one.
    public func hit(track: Int, step: Int, note: UInt8) -> Hit? {
        guard has(track: track, step: step) else { return nil }
        return tracks[track].steps[step].first { $0.note == note }
    }

    /// Turn a step on or off for a note, as a tap in the step editor does: a hit with the note
    /// is taken out, and where there is none `hit` is put in.
    public func toggling(_ hit: Hit, track: Int, step: Int) -> PlayPattern {
        self.hit(track: track, step: step, note: hit.note) == nil
            ? adding(hit, track: track, step: step) : removing(note: hit.note, track: track, step: step)
    }

    /// Give the hit with this note on a step another velocity, held to 1 to 127. Nothing
    /// changes where there is no such hit.
    public func settingVelocity(_ velocity: Int, track: Int, step: Int, note: UInt8) -> PlayPattern {
        guard var hit = hit(track: track, step: step, note: note) else { return self }
        hit.velocity = UInt8(min(max(velocity, 1), 127))
        return adding(hit, track: track, step: step)
    }

    /// Give the hit with this note on a step a chance of playing, as passes in a hundred; 100
    /// or more is every pass. Nothing changes where there is no such hit.
    public func settingChance(_ percent: Int, track: Int, step: Int, note: UInt8) -> PlayPattern {
        guard var hit = hit(track: track, step: step, note: note) else { return self }
        hit.chance = percent >= 100 ? nil : UInt8(max(percent, Hit.chanceRange.lowerBound))
        return adding(hit, track: track, step: step)
    }

    /// Make the hit with this note on a step sound `times` within the step, 1 to 4. Nothing
    /// changes where there is no such hit.
    public func settingRatchet(_ times: Int, track: Int, step: Int, note: UInt8) -> PlayPattern {
        guard var hit = hit(track: track, step: step, note: note) else { return self }
        hit.ratchet = times < Hit.ratchetRange.lowerBound ? nil : UInt8(min(times, Hit.ratchetRange.upperBound))
        return adding(hit, track: track, step: step)
    }

    /// Take one note (one drum pad) out of every step of a layer.
    public func clearing(track: Int, note: UInt8) -> PlayPattern {
        guard tracks.indices.contains(track) else { return self }
        var pattern = self
        for step in pattern.tracks[track].steps.indices {
            pattern.tracks[track].steps[step].removeAll { $0.note == note }
        }
        return pattern
    }

    /// How many times a note (a drum pad) is on a layer's grid.
    public func hitCount(track: Int, note: UInt8) -> Int {
        guard tracks.indices.contains(track) else { return 0 }
        return tracks[track].steps.reduce(0) { count, hits in count + hits.filter { $0.note == note }.count }
    }

    /// The hits of a layer that began sounding in the last `window` frames before `heardFrame`
    /// (frames into the loop of what is being heard): what the screen lights up. Looks across
    /// the loop's seam, so the last step still shows just after the loop comes round.
    public func hitsSounding(track: Int, heardFrame: Double, window: Double) -> [Hit] {
        guard tracks.indices.contains(track), stepCount > 0 else { return [] }
        let timing = timing
        let length = Double(timing.loopFrames)
        let steps = tracks[track].steps
        let around = Int((heardFrame / timing.framesPerStep).rounded(.down))
        // Enough steps back to cover the window, and one forward for a step swung early of the
        // even grid (none is, but rounding can put a frame one step on).
        let back = Int((window / timing.framesPerStep).rounded(.up)) + 1
        var found: [Hit] = []
        for candidate in (around - back)...(around + 1) {
            let step = ((candidate % stepCount) + stepCount) % stepCount
            guard steps.indices.contains(step), !steps[step].isEmpty else { continue }
            var since = heardFrame - Double(timing.triggerFrame(step))
            if since < 0 { since += length }
            if since < window { found += steps[step] }
        }
        return found
    }

    /// The largest number of bars this meter allows.
    public var maxBars: Int { max(1, Self.maxSteps / max(1, meter.stepsPerBar)) }

    /// The lengths a player can choose in this meter.
    public var barChoices: [Int] { [1, 2, 4, 8].filter { $0 <= maxBars } }

    /// The pattern in another meter: the same layers and settings, emptied, since steps counted
    /// in one meter mean nothing in another. The length is kept if the new meter allows it.
    public func withMeter(_ newMeter: Meter) -> PlayPattern {
        guard newMeter != meter else { return self }
        var pattern = PlayPattern(tempo: tempo, meter: newMeter, bars: bars, swing: swing)
        pattern.tonic = tonic
        pattern.mode = mode
        pattern.effects = effects
        pattern.backing = backing
        pattern.tracks = tracks.map { track in
            var track = track
            track.steps = Array(repeating: [], count: pattern.stepCount)
            track.motion = nil
            return track
        }
        // Both scenes are emptied; the loop keeps the two, and the one on screen.
        pattern.scene = scene
        pattern.other = other.map { $0.map { _ in Part(steps: Array(repeating: [], count: pattern.stepCount)) } }
        return pattern
    }

    /// The pattern with its pads laid out in another key. The notes in the loop do not move.
    public func withKey(tonic newTonic: Int, mode newMode: String) -> PlayPattern {
        var pattern = self
        pattern.tonic = ((newTonic % 12) + 12) % 12
        pattern.mode = newMode
        return pattern
    }

    /// What the next layer added will be: a bass first, then keys, then a lead.
    public var nextTrack: Track? {
        guard tracks.count < Self.maxTracks else { return nil }
        let synths = tracks.filter { $0.lens == .synth }.count
        let (patch, octave) = [(1, 2), (4, 4), (2, 4)][min(synths, 2)]
        return Track(lens: .synth, patch: patch, octave: octave, stepCount: stepCount)
    }

    /// The pattern with one more layer, empty. Unchanged when it is full.
    public func addingTrack() -> PlayPattern {
        guard let track = nextTrack else { return self }
        var pattern = self
        pattern.tracks.append(track)
        pattern.other?.append(Part(steps: track.steps))
        return pattern
    }

    /// The pattern with one layer's settings changed, each held within its range. A layer's
    /// lens, its hits and its motion are not settings: `change` cannot alter them.
    public func settingTrack(_ index: Int, _ change: (inout Track) -> Void) -> PlayPattern {
        guard tracks.indices.contains(index) else { return self }
        var pattern = self
        var track = pattern.tracks[index]
        change(&track)
        track.lens = tracks[index].lens
        track.steps = tracks[index].steps
        track.motion = tracks[index].motion
        let patches = track.lens == .synth ? SynthPatch.all.count : DrumKit.all.count
        track.patch = min(max(track.patch, 0), patches - 1)
        track.octave = min(max(track.octave, Self.octaveRange.lowerBound), Self.octaveRange.upperBound)
        track.volume = min(max(track.volume, 0), 1)
        track.pan = min(max(track.pan, -1), 1)
        track.echo = track.echo.flatMap { $0 > 0 ? min($0, 1) : nil }
        track.transpose = Self.usable(transpose: track.transpose, lens: track.lens)
        pattern.tracks[index] = track
        return pattern
    }

    /// A layer's transposition held to its range: none on the drums, and none for 0.
    static func usable(transpose: Int?, lens: Lens) -> Int? {
        guard lens == .synth, let transpose, transpose != 0 else { return nil }
        return min(max(transpose, transposeRange.lowerBound), transposeRange.upperBound)
    }

    /// The layer's sound is a texture, played from the surface and not the pads.
    public func isTexture(_ index: Int) -> Bool {
        guard tracks.indices.contains(index), tracks[index].lens == .synth,
            SynthPatch.all.indices.contains(tracks[index].patch)
        else { return false }
        return SynthPatch.all[tracks[index].patch].isTexture
    }

    /// What a layer is called: its kit or its patch.
    public func trackName(_ index: Int) -> String {
        guard tracks.indices.contains(index) else { return "" }
        let track = tracks[index]
        switch track.lens {
        case .drums: return "Drums"
        case .synth: return SynthPatch.all[min(max(track.patch, 0), SynthPatch.all.count - 1)].name
        }
    }

    /// The pattern at another tempo or swing, each held within its range.
    public func withTempo(_ newTempo: Double) -> PlayPattern {
        var pattern = self
        pattern.tempo = min(max(newTempo, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
        return pattern
    }

    /// The pattern with a recorded loop under it, or with `nil` without. The tempo and length
    /// are left as they are: `backed` fits them to a loop.
    public func withBacking(_ backing: Backing?) -> PlayPattern {
        var pattern = self
        pattern.backing = backing
        return pattern
    }

    /// The pattern with its backing loop sounding `semitones` above where it was recorded, and
    /// the pads' key moved by as much as the loop has moved, so they stay in key with it.
    /// The notes in the loop of pads do not move. Nothing changes without a backing.
    public func withBackingTransposed(_ semitones: Int) -> PlayPattern {
        guard let backing else { return self }
        let new = Backing(loop: backing.loop, volume: backing.volume, muted: backing.muted, transpose: semitones)
        var pattern = withKey(tonic: tonic + (new.transpose ?? 0) - (backing.transpose ?? 0), mode: mode)
        pattern.backing = new
        return pattern
    }

    /// The pattern fitted to a recorded loop and playing over it: of the lengths the meter
    /// allows, the one whose tempo comes nearest the loop's own, at exactly the tempo that makes
    /// a pass of the pattern as long as the loop. An empty pattern also takes the loop's meter
    /// when that is three, four or five beats in a bar; one with hits keeps its own, since a
    /// change of meter would empty it.
    ///
    /// `seconds` is the loop's length, `tempo` its beats a minute as it was read (nil to go by
    /// the pattern's), `beatsPerBar` its meter as it was read (nil to keep the pattern's).
    public func backed(by loop: UUID, seconds: Double, tempo loopTempo: Double? = nil, beatsPerBar: Int? = nil) -> PlayPattern {
        guard seconds.isFinite, seconds > 0 else { return self }
        var pattern = self
        if isEmpty, let beatsPerBar, beatsPerBar != meter.beatsPerBar || meter.stepsPerBeat != 4,
            let meter = [Meter.threeFour, .fourFour, .fiveFour].first(where: { $0.beatsPerBar == beatsPerBar })
        {
            pattern = pattern.withMeter(meter)
        }
        let aim = loopTempo.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? tempo
        let beats = Double(pattern.meter.beatsPerBar)
        func fit(_ bars: Int) -> Double { Double(bars) * beats * 60 / seconds }
        func distance(_ bars: Int) -> Double {
            let exact = fit(bars)
            // A tempo out of range is held to the range, and the loop then plays stretched:
            // such a length is chosen only when none fits.
            let outside = Self.tempoRange.contains(exact) ? 0.0 : 10
            return abs(log2(exact / aim)) + outside
        }
        let bars = pattern.barChoices.min { distance($0) < distance($1) } ?? pattern.bars
        pattern = pattern.resized(bars: bars).withTempo(fit(bars))
        pattern.backing = Backing(loop: loop, volume: backing?.volume ?? 0.8)
        return pattern
    }

    public func withSwing(_ newSwing: Double) -> PlayPattern {
        var pattern = self
        pattern.swing = min(max(newSwing, Self.swingRange.lowerBound), Self.swingRange.upperBound)
        return pattern
    }

    /// The pattern at another length. Growing repeats what is there from its start, motion
    /// included; shrinking keeps the first bars. A note that would run past the new end is cut to fit.
    public func resized(bars newBars: Int) -> PlayPattern {
        let newBars = min(max(newBars, 1), maxBars)
        guard newBars != bars else { return self }
        var pattern = self
        let oldCount = stepCount
        pattern.bars = newBars
        let newCount = pattern.stepCount
        for track in pattern.tracks.indices {
            let part = Self.resized(
                Part(steps: tracks[track].steps, motion: tracks[track].motion), from: oldCount, to: newCount)
            pattern.tracks[track].steps = part.steps
            pattern.tracks[track].motion = part.motion
        }
        pattern.other = other.map { $0.map { Self.resized($0, from: oldCount, to: newCount) } }
        return pattern
    }

    private static func resized(_ part: Part, from oldCount: Int, to newCount: Int) -> Part {
        var new = Part(steps: [], motion: part.motion)
        new.steps = (0..<newCount).map { step in
            guard oldCount > 0, part.steps.count == oldCount else { return [] }
            return part.steps[step % oldCount].map { hit in
                var hit = hit
                hit.length = UInt8(min(Int(hit.length), newCount))
                return hit
            }
        }
        if let lane = part.motion, lane.count == oldCount, oldCount > 0 {
            let longer = (0..<newCount).map { lane[$0 % oldCount] }
            new.motion = longer.contains { $0 != nil } ? longer : nil
        }
        return new
    }

    /// The commands that turn an engine holding `old` into one holding `new`, or nil when only
    /// loading `new` whole will do: the two differ in structure (length, meter, the number of
    /// layers, a layer's lens or patch), or in more than `maxCommands` ways.
    ///
    /// Another scene on screen is one command, which the engine follows at the loop's start;
    /// a second scene that is new is a copy the engine makes of the one it has.
    public static func commands(from old: PlayPattern, to new: PlayPattern) -> [PlayCommand]? {
        guard old.meter == new.meter, old.bars == new.bars, old.tracks.count == new.tracks.count,
            new.tracks.count <= maxTracks
        else { return nil }
        var commands: [PlayCommand] = []
        var old = old
        if old.other == nil, new.other != nil {
            commands.append(.copyScene)
            old = old.withSecondScene()
        }
        if old.sceneIndex != new.sceneIndex {
            commands.append(.setScene(UInt8(new.sceneIndex)))
            old = old.showingScene(new.sceneIndex)
        }
        // The scene out of sight is changed only by edits that need a load anyway. Where the
        // new pattern has no second scene, the engine's is never played again and may stay.
        if new.other != nil, old.other != new.other { return nil }
        if old.tempo != new.tempo { commands.append(.setTempo(new.tempo)) }
        // Which loop it is, is not the engine's to know: whoever plays the pattern loads it.
        if let backing = new.backing, old.backing?.volume != backing.volume || old.backing?.muted != backing.muted {
            commands.append(.setBacking(volume: backing.volume, muted: backing.muted))
        }
        if old.swing != new.swing { commands.append(.setSwing(new.swing)) }
        // The reverb is not the engine's: whoever plays the pattern sets it on its own unit.
        if old.fx.echoSteps != new.fx.echoSteps || old.fx.echoFeedback != new.fx.echoFeedback {
            commands.append(.setEcho(steps: UInt8(new.fx.echoSteps), feedback: new.fx.echoFeedback))
        }
        for (index, (before, after)) in zip(old.tracks, new.tracks).enumerated() {
            guard before.lens == after.lens, before.patch == after.patch, before.steps.count == after.steps.count,
                (before.motion?.count ?? before.steps.count) == before.steps.count,
                (after.motion?.count ?? after.steps.count) == after.steps.count
            else { return nil }
            let track = UInt8(index)
            if before.octave != after.octave || before.volume != after.volume || before.pan != after.pan
                || before.muted != after.muted
            {
                commands.append(
                    .setTrack(
                        track: track, patch: UInt8(clamping: after.patch), octave: Int8(clamping: after.octave),
                        volume: after.volume, pan: after.pan, muted: after.muted))
            }
            if before.echo != after.echo { commands.append(.setSend(track: track, echo: after.echo ?? 0)) }
            if before.transpose != after.transpose {
                commands.append(.setTranspose(track: track, semitones: Int8(clamping: after.transpose ?? 0)))
            }
            if before.motion != after.motion {
                if let lane = after.motion {
                    for step in lane.indices where before.motion?[step] != lane[step] {
                        commands.append(.setMotion(track: track, step: UInt16(step), motion: lane[step]))
                    }
                } else {
                    commands.append(.clearMotion(track))
                }
            }
            guard before.steps != after.steps else { continue }
            if after.hitCount == 0 {
                commands.append(.clearTrack(track))
                continue
            }
            for step in after.steps.indices where before.steps[step] != after.steps[step] {
                let was = before.steps[step]
                let now = Array(after.steps[step].suffix(slotsPerStep))
                // The engine keeps a step's hits in the order they arrived, and that order is
                // heard (a closed hat cuts an open one only if it comes after). Hits that stay
                // keep their places, so the step can be patched only when the new step is those
                // hits followed by the new ones; otherwise it is emptied and written again.
                let kept = was.filter { hit in now.contains { $0.note == hit.note } }
                let patchable = now.count >= kept.count && zip(now, kept).allSatisfy { $0.note == $1.note }
                for hit in was where !patchable || !now.contains(where: { $0.note == hit.note }) {
                    commands.append(.removeHit(track: track, step: UInt16(step), note: hit.note))
                }
                for (place, hit) in now.enumerated() where !patchable || place >= kept.count || kept[place] != hit {
                    commands.append(.addHit(track: track, step: UInt16(step), hit: hit, live: false))
                }
            }
        }
        return commands.count <= maxCommands ? commands : nil
    }
}
