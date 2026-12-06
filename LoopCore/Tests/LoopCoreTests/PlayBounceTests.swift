import Testing

@testable import LoopCore

@Suite struct PlayBounceTests {
    /// A kick on the last step of a bar at 120: it rings for seconds, well past the loop's end.
    private var lateKick: PlayPattern {
        var pattern = PlayPattern(tempo: 120)
        pattern.tracks[0].steps[15] = [Hit(note: 0, velocity: 127)]
        return pattern
    }

    @Test(arguments: [(120.0, Meter.fourFour, 1), (93.7, .sevenEight, 2), (100, .sixEight, 4)])
    func isExactlyOneLoopLong(tempo: Double, meter: Meter, bars: Int) {
        let pattern = PlayPattern(tempo: tempo, meter: meter, bars: bars)
        let audio = PlayBounce.render(pattern)
        #expect(audio.samples.count == pattern.timing.loopFrames)
        #expect(audio.sampleRate == 48_000)
    }

    @Test func anEmptyPatternIsSilence() {
        #expect(PlayBounce.render(PlayPattern()).samples.allSatisfy { $0 == 0 })
    }

    /// The kick's tail is at the start of the loop, before any hit: the seam is continuous.
    @Test func aTailWrapsToTheStart() {
        let audio = PlayBounce.render(lateKick)
        #expect(audio.samples[..<6000].contains { abs($0) > 0.05 })
        // A single pass has nothing there yet.
        #expect(PlayBounce.render(lateKick, passes: 1).samples[..<90_000].allSatisfy { $0 == 0 })
        // The last frame runs on into the first as closely as any two neighbours do.
        let seam = abs(audio.samples[0] - audio.samples[audio.samples.count - 1])
        let usual = zip(audio.samples.dropFirst(), audio.samples).map { abs($0 - $1) }.max() ?? 0
        #expect(seam <= usual)
    }

    /// It is the engine's own second pass, the two channels averaged.
    @Test func isTheEnginesSecondPass() {
        var pattern = lateKick
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, pan: -0.5, stepCount: 16))
        pattern.tracks[1].steps[2] = [Hit(note: 60, length: 3), Hit(note: 67, length: 3)]
        var engine = PlayEngine(pattern: pattern)
        engine.apply(.setPlaying(true))
        _ = LoopCoreTests.render(&engine, frames: 96_000)
        let second = LoopCoreTests.render(&engine, frames: 96_000, block: 777)
        let want = zip(second.left, second.right).map { 0.5 * ($0 + $1) }
        #expect(PlayBounce.render(pattern).samples == want)
        // Further passes change nothing: the loop has settled by its second.
        #expect(PlayBounce.render(pattern, passes: 3).samples == want)
    }

    @Test func mutedLayersAndTheMetronomeAreLeftOut() {
        var pattern = lateKick
        pattern.tracks[0].muted = true
        #expect(PlayBounce.render(pattern).samples.allSatisfy { $0 == 0 })
    }

    /// The bridge to the analysis: four bars of C, G, Am, F made in Create mode and bounced are
    /// read as that, at the tempo and in the key they were made in.
    @Test func aBouncedPatternIsReadByTheAnalysis() async throws {
        var pattern = PlayPattern(tempo: 100, bars: 4)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 1, stepCount: pattern.stepCount))
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, stepCount: pattern.stepCount))
        for (bar, chord) in [[48, 52, 55], [43, 47, 50], [45, 48, 52], [41, 45, 48]].enumerated() {
            for beat in 0..<4 {
                let step = bar * 16 + beat * 4
                pattern = pattern.adding(Hit(note: 0), track: 0, step: step)
                    .adding(Hit(note: 2), track: 0, step: step + 2)
                    .adding(Hit(note: UInt8(chord[0] - 12), length: 3), track: 1, step: step)
                for note in chord {
                    pattern = pattern.adding(Hit(note: UInt8(note + 12), length: 3), track: 2, step: step)
                }
            }
        }
        let analysis = try await LoopAnalyzer().analyze(Signal.loopFeatures(PlayBounce.render(pattern)))
        #expect(analysis.tempo == 100)
        #expect(analysis.beatsPerBar == 4)
        #expect(analysis.keys?.first?.name == "C major")
        #expect((analysis.chords ?? []).map(\.name) == ["C", "G", "Am", "F"])
    }
}
