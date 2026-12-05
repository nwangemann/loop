import Testing

@testable import LoopCore

/// The next `frames` of an engine, rendered `block` frames at a time.
func render(_ engine: inout PlayEngine, frames: Int, block: Int = 512) -> (left: [Float], right: [Float]) {
    var left = [Float](repeating: 0, count: frames)
    var right = [Float](repeating: 0, count: frames)
    left.withUnsafeMutableBufferPointer { left in
        right.withUnsafeMutableBufferPointer { right in
            var done = 0
            while done < frames {
                let count = min(block, frames - done)
                engine.render(
                    left: UnsafeMutableBufferPointer(rebasing: left[done..<done + count]),
                    right: UnsafeMutableBufferPointer(rebasing: right[done..<done + count]))
                done += count
            }
        }
    }
    return (left, right)
}

/// Frames where sound starts after at least `quiet` frames of exact silence.
func onsets(_ samples: [Float], quiet: Int = 1000) -> [Int] {
    var found: [Int] = []
    var silent = quiet
    for (frame, sample) in samples.enumerated() {
        if sample == 0 {
            silent += 1
        } else {
            if silent >= quiet { found.append(frame) }
            silent = 0
        }
    }
    return found
}

@Suite struct PlayEngineTests {
    /// The closed hat: short enough to be silent again before the next beat.
    static let hat: UInt8 = 2

    /// One bar of 4/4 at 120 with the hat on every beat: steps 0, 4, 8, 12.
    private func fourHats(swing: Double = 0) -> PlayPattern {
        var pattern = PlayPattern(tempo: 120, swing: swing)
        for step in [0, 4, 8, 12] { pattern.tracks[0].steps[step] = [Hit(note: Self.hat)] }
        return pattern
    }

    private func playing(_ pattern: PlayPattern) -> PlayEngine {
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        return engine
    }

    @Test func silentUntilStarted() {
        var engine = PlayEngine(pattern: fourHats())
        #expect(render(&engine, frames: 30_000).left.allSatisfy { $0 == 0 })
        #expect(engine.frame == 0)
    }

    @Test func hitsLandOnTheirExactFrames() {
        var engine = playing(fourHats())
        let out = render(&engine, frames: 96_000)
        #expect(onsets(out.left) == [0, 24_000, 48_000, 72_000])
        #expect(out.left == out.right)
        #expect(engine.loopCount == 1)
        #expect(engine.frame == 0)
    }

    /// A tempo whose steps are not whole frames still fires each on its rounded frame.
    @Test func hitsLandOnRoundedFramesAtAnAwkwardTempo() {
        var pattern = fourHats()
        pattern.tempo = 93.7
        var engine = playing(pattern)
        let timing = pattern.timing
        let out = render(&engine, frames: timing.loopFrames)
        #expect(onsets(out.left) == [0, 4, 8, 12].map(timing.triggerFrame))
    }

    @Test(arguments: [64, 4099, 96_000 * 3])
    func theBlockSizeChangesNothing(block: Int) {
        var reference = playing(fourHats())
        var other = playing(fourHats())
        let want = render(&reference, frames: 96_000 * 3, block: 512)
        #expect(render(&other, frames: 96_000 * 3, block: block).left == want.left)
    }

    /// Every pass after the first is the same samples. (The first differs only in having no
    /// tails from a pass before it.)
    @Test func theLoopRepeatsExactly() {
        var pattern = fourHats()
        pattern.tracks[0].steps[0].append(Hit(note: 0))
        pattern.tracks[0].steps[14] = [Hit(note: 3), Hit(note: 1, velocity: 80)]
        var engine = playing(pattern)
        _ = render(&engine, frames: 96_000)
        let second = render(&engine, frames: 96_000, block: 480)
        let third = render(&engine, frames: 96_000, block: 333)
        #expect(second.left == third.left)
        #expect(second.left.contains { $0 != 0 })
    }

    @Test func swingDelaysTheOddSteps() {
        var pattern = PlayPattern(tempo: 120, swing: 0.25)
        pattern.tracks[0].steps[2] = [Hit(note: Self.hat)]
        pattern.tracks[0].steps[7] = [Hit(note: Self.hat)]
        var engine = playing(pattern)
        #expect(onsets(render(&engine, frames: 96_000).left) == [12_000, 42_000 + 1500])
    }

    /// Halving the tempo part of the way through a beat doubles what is left of it.
    @Test func aTempoChangeKeepsThePlaceInTheLoop() {
        var engine = playing(fourHats())
        // Far enough past the hat on beat 2 for it to have died away.
        _ = render(&engine, frames: 40_000)
        engine.apply(.setTempo(60))
        #expect(engine.frame == 80_000)
        let out = render(&engine, frames: 96_000)
        #expect(onsets(out.left) == [16_000, 64_000])
    }

    @Test func aSwingChangeNeverRepeatsAStep() {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks[0].steps[3] = [Hit(note: Self.hat)]
        var engine = playing(pattern)
        // Just past step 3 at 18 000; more swing would put its frame ahead again.
        _ = render(&engine, frames: 18_100)
        engine.apply(.setSwing(0.4))
        // The hat rings for about 14 600 frames, so the first hit is over by 15 000 here; a
        // second, at its new frame 1 900 frames in, would still be sounding.
        #expect(render(&engine, frames: 70_000).left[15_000...].allSatisfy { $0 == 0 })
    }

    @Test func aTapIsHeardAtOnceEvenWhenStopped() {
        var engine = PlayEngine()
        _ = render(&engine, frames: 500)
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        #expect(onsets(render(&engine, frames: 4000).left) == [0])
    }

    /// The tap that starts the loop is written to step 0 and heard once, not twice.
    @Test func startingWithATapSoundsItOnce() {
        var engine = PlayEngine(pattern: PlayPattern(tempo: 120))
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.addHit(track: 0, step: 0, hit: Hit(note: Self.hat), live: true))
        engine.apply(.setPlaying(true))

        var reference = PlayEngine()
        reference.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))

        let first = render(&engine, frames: 96_000)
        #expect(first.left == render(&reference, frames: 96_000).left)
        // From the second pass on the sequencer plays it.
        #expect(onsets(render(&engine, frames: 96_000).left) == [0])
    }

    /// A tap a little ahead of its step is not sounded again when the step arrives.
    @Test func anEarlyTapIsNotDoubled() {
        var engine = playing(PlayPattern(tempo: 120))
        _ = render(&engine, frames: 23_000)
        engine.apply(.noteOn(track: 0, note: Self.hat, velocity: 100))
        engine.apply(.addHit(track: 0, step: 4, hit: Hit(note: Self.hat), live: true))
        // Rest of this pass: only the tap itself, at once.
        #expect(onsets(render(&engine, frames: 73_000).left) == [0])
        // Next pass: the step, on its frame.
        #expect(onsets(render(&engine, frames: 96_000).left) == [24_000])
    }

    /// A tap a little behind its step waits for the next pass, when it plays.
    @Test func aLateTapPlaysNextTime() {
        var engine = playing(PlayPattern(tempo: 120))
        _ = render(&engine, frames: 25_000)
        engine.apply(.addHit(track: 0, step: 4, hit: Hit(note: Self.hat), live: true))
        #expect(onsets(render(&engine, frames: 71_000).left).isEmpty)
        #expect(onsets(render(&engine, frames: 96_000).left) == [24_000])
    }

    /// A tap just before the loop's end belongs to step 0, across the seam.
    @Test func anEarlyTapAcrossTheSeamIsNotDoubled() {
        var engine = playing(PlayPattern(tempo: 120))
        _ = render(&engine, frames: 95_000)
        engine.apply(.addHit(track: 0, step: 0, hit: Hit(note: Self.hat), live: true))
        #expect(onsets(render(&engine, frames: 1000 + 96_000).left).isEmpty)
        #expect(onsets(render(&engine, frames: 96_000).left) == [0])
    }

    /// A hit written by an edit, not played, sounds as soon as its step comes.
    @Test func anEditedHitPlaysTheSamePass() {
        var engine = playing(PlayPattern(tempo: 120))
        _ = render(&engine, frames: 23_000)
        engine.apply(.addHit(track: 0, step: 4, hit: Hit(note: Self.hat), live: false))
        #expect(onsets(render(&engine, frames: 73_000).left) == [1000])
    }

    @Test func removingAndClearing() {
        var engine = playing(fourHats())
        engine.apply(.removeHit(track: 0, step: 4, note: Self.hat))
        #expect(engine.hits(track: 0, step: 4).isEmpty)
        #expect(onsets(render(&engine, frames: 96_000).left) == [0, 48_000, 72_000])
        engine.apply(.clearTrack(0))
        #expect(onsets(render(&engine, frames: 96_000).left).isEmpty)
    }

    @Test func aStepHoldsSixNotesAndReplacesTheSameNote() {
        var engine = PlayEngine()
        for note in UInt8(0)..<8 {
            engine.apply(.addHit(track: 0, step: 1, hit: Hit(note: note), live: false))
        }
        #expect(engine.hits(track: 0, step: 1).map(\.note) == [2, 3, 4, 5, 6, 7])
        engine.apply(.addHit(track: 0, step: 1, hit: Hit(note: 4, velocity: 9), live: false))
        #expect(engine.hits(track: 0, step: 1).count == 6)
        #expect(engine.hits(track: 0, step: 1)[2].velocity == 9)
    }

    @Test func aMutedTrackIsSilentAndComesBackOnItsNextHit() {
        var engine = playing(fourHats())
        engine.apply(.setTrack(track: 0, patch: 0, octave: 4, volume: 0.8, pan: 0, muted: true))
        #expect(render(&engine, frames: 96_000).left.allSatisfy { $0 == 0 })
        engine.apply(.setTrack(track: 0, patch: 0, octave: 4, volume: 0.8, pan: 0, muted: false))
        #expect(onsets(render(&engine, frames: 96_000).left) == [0, 24_000, 48_000, 72_000])
    }

    @Test func panAndVolume() {
        var engine = playing(fourHats())
        engine.apply(.setTrack(track: 0, patch: 0, octave: 4, volume: 0.5, pan: -1, muted: false))
        let out = render(&engine, frames: 24_000)
        #expect(out.right.allSatisfy { abs($0) < 1e-7 })
        #expect(out.left.contains { $0 != 0 })

        var loud = playing(fourHats())
        loud.apply(.setTrack(track: 0, patch: 0, octave: 4, volume: 1, pan: -1, muted: false))
        let peak: ([Float]) -> Float = { $0.map(abs).max() ?? 0 }
        #expect(abs(peak(out.left) * 2 - peak(render(&loud, frames: 24_000).left)) < 1e-4)
    }

    /// The closed hat cuts the open one within a few milliseconds.
    @Test func theClosedHatChokesTheOpenHat() {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks[0].steps[0] = [Hit(note: 3)]
        var alone = playing(pattern)
        let ringing = render(&alone, frames: 12_000).left
        #expect(ringing[7000...].contains { abs($0) > 0.001 })

        pattern.tracks[0].steps[1] = [Hit(note: Self.hat, velocity: 1)]
        var choked = playing(pattern)
        let cut = render(&choked, frames: 12_000).left
        #expect(cut[..<6000] == ringing[..<6000])
        // The closed hat at velocity 1 is nearly silent, so what is left is the open hat's fade.
        #expect(cut[7000...].allSatisfy { abs($0) < 0.001 })
    }

    @Test func theMetronomeClicksOnBeatsHigherOnTheBar() {
        var engine = playing(PlayPattern(tempo: 120, meter: .threeFour, bars: 2))
        engine.apply(.setMetronome(true))
        let out = render(&engine, frames: 144_000).left
        // A sine starts from zero, so a click's first sound is one frame after its beat.
        #expect(onsets(out, quiet: 5000) == [0, 24_000, 48_000, 72_000, 96_000, 120_000].map { $0 + 1 })
        // 1600 Hz on the bar line, 1000 Hz on the other beats: count the zero crossings.
        let crossings: (Int) -> Int = { start in
            zip(out[start..<start + 480], out[start + 1...start + 480]).filter { ($0 < 0) != ($1 < 0) }.count
        }
        #expect(abs(crossings(100) - 32) <= 2)
        #expect(abs(crossings(24_100) - 20) <= 2)
        #expect(abs(crossings(72_100) - 32) <= 2)
    }

    @Test func stoppingReturnsToTheTop() {
        var engine = playing(fourHats())
        _ = render(&engine, frames: 30_000)
        engine.apply(.setPlaying(false))
        #expect(engine.frame == 0)
        _ = render(&engine, frames: 48_000)
        #expect(engine.frame == 0)
        engine.apply(.setPlaying(true))
        #expect(onsets(render(&engine, frames: 96_000).left) == [0, 24_000, 48_000, 72_000])
    }

    @Test func allNotesOffSilencesQuickly() {
        var engine = PlayEngine()
        engine.apply(.noteOn(track: 0, note: 3, velocity: 127))
        _ = render(&engine, frames: 2000)
        engine.apply(.allNotesOff)
        #expect(render(&engine, frames: 4000).left[960...].allSatisfy { $0 == 0 })
    }

    /// Loading a longer pattern while playing keeps the place and plays the new hits.
    @Test func loadingKeepsThePlace() {
        var engine = playing(fourHats())
        // Far enough past the hat on beat 2 for it to have died away.
        _ = render(&engine, frames: 40_000)
        var longer = PlayPattern(tempo: 120, bars: 2)
        longer.tracks[0].steps[20] = [Hit(note: Self.hat)]
        engine.load(longer)
        #expect(engine.frame == 40_000)
        #expect(engine.isPlaying)
        let out = render(&engine, frames: 152_000).left
        #expect(onsets(out) == [120_000 - 40_000])
        #expect(engine.frame == 0)
    }

    /// Six pads at full velocity on a step, on four layers at full volume, stay within ±1.
    @Test func theOutputNeverReachesOne() {
        var pattern = PlayPattern(tempo: 120)
        for _ in 1..<PlayPattern.maxTracks {
            pattern.tracks.append(PlayPattern.Track(lens: .drums, volume: 1, stepCount: pattern.stepCount))
        }
        for track in pattern.tracks.indices {
            pattern.tracks[track].volume = 1
            for step in stride(from: 0, to: 16, by: 2) {
                pattern.tracks[track].steps[step] = [0, 1, 3, 4, 5, 6].map { Hit(note: $0, velocity: 127) }
            }
        }
        var engine = playing(pattern)
        engine.apply(.setMetronome(true))
        let out = render(&engine, frames: 96_000)
        #expect(out.left.allSatisfy { abs($0) <= 1 && $0.isFinite })
        #expect(out.left.contains { abs($0) > 0.9 })
    }

    @Test func theCeilingLeavesQuietSoundAlone() {
        #expect(PlayEngine.ceiling(0.5) == 0.5)
        #expect(PlayEngine.ceiling(-0.7) == -0.7)
        #expect(PlayEngine.ceiling(0.9) < 0.9)
        #expect(PlayEngine.ceiling(0.9) > 0.7)
        #expect(PlayEngine.ceiling(-50) == -1)
    }
}
