import Foundation
import Testing

@testable import LoopCore

@Suite struct PlayPatternTests {
    @Test func aSixteenthAt120IsSixThousandFrames() {
        let timing = PlayPattern(tempo: 120, meter: .fourFour, bars: 2).timing
        #expect(timing.framesPerStep == 6000)
        #expect(timing.stepCount == 32)
        #expect(timing.loopFrames == 192_000)
        #expect(timing.triggerFrame(0) == 0)
        #expect(timing.triggerFrame(5) == 30_000)
    }

    @Test func stepCountsFollowTheMeter() {
        #expect(PlayPattern(meter: .threeFour, bars: 1).stepCount == 12)
        #expect(PlayPattern(meter: .sixEight, bars: 1).stepCount == 12)
        #expect(PlayPattern(meter: .sevenEight, bars: 2).stepCount == 28)
        #expect(PlayPattern(meter: .fiveFour, bars: 8).stepCount == 160)
    }

    /// In 6/8 the tempo counts the dotted quarter: a bar of two beats at 60 lasts two seconds.
    @Test func sixEightCountsTheDottedQuarter() {
        let timing = PlayPattern(tempo: 60, meter: .sixEight, bars: 1).timing
        #expect(timing.loopFrames == 96_000)
        #expect(timing.framesPerStep == 8000)
    }

    @Test(arguments: [0.0, 0.4], [61.0, 93.7, 120, 137.3, 200])
    func stepsStayInOrderInsideTheLoop(swing: Double, tempo: Double) {
        for (_, meter) in Meter.named {
            for bars in [1, 2, 4, 8] {
                let timing = PlayPattern(tempo: tempo, meter: meter, bars: bars, swing: swing).timing
                var last = -1
                for step in 0..<timing.stepCount {
                    let frame = timing.triggerFrame(step)
                    #expect(frame > last, "\(meter.name) \(bars) bars, step \(step)")
                    last = frame
                }
                #expect(last < timing.loopFrames)
            }
        }
    }

    @Test func swingDelaysOddStepsOnly() {
        let timing = PlayPattern(tempo: 120, swing: 0.25).timing
        #expect(timing.triggerFrame(2) == 12_000)
        #expect(timing.triggerFrame(3) == 18_000 + 1500)
    }

    /// 7/8 has two steps to the beat, so it swings; a meter with three would not.
    @Test func swingNeedsAnEvenBeat() {
        #expect(PlayPattern(meter: .sevenEight, swing: 0.3).timing.swing == 0.3)
        #expect(PlayTiming(tempo: 100, meter: Meter(beatsPerBar: 4, stepsPerBeat: 3), bars: 1, swing: 0.3).swing == 0)
    }

    @Test func anEmptyPatternHasOneDrumLayer() {
        let pattern = PlayPattern(meter: .threeFour, bars: 2)
        #expect(pattern.tracks.count == 1)
        #expect(pattern.tracks[0].lens == .drums)
        #expect(pattern.tracks[0].steps.count == 24)
        #expect(pattern.isEmpty)
    }

    @Test func settingsAreHeldInRange() {
        let pattern = PlayPattern(tempo: 900, meter: .fiveFour, bars: 64, swing: 2)
        #expect(pattern.tempo == 200)
        #expect(pattern.swing == 0.4)
        #expect(pattern.stepCount <= PlayPattern.maxSteps)
        #expect(pattern.bars == 12)
    }

    @Test func meterNames() {
        #expect(Meter.sixEight.name == "6/8")
        #expect(Meter(beatsPerBar: 5, stepsPerBeat: 3).name == "5 × 3")
    }

    @Test func survivesJSON() throws {
        var pattern = PlayPattern(tempo: 96, meter: .sevenEight, bars: 2, swing: 0.2)
        pattern.tracks.append(PlayPattern.Track(lens: .synth, patch: 1, octave: 2, stepCount: pattern.stepCount))
        pattern.tracks[0].steps[0] = [Hit(note: 0, velocity: 127)]
        pattern.tracks[1].steps[5] = [Hit(note: 43, velocity: 90, length: 3)]
        let decoded = try JSONDecoder().decode(PlayPattern.self, from: JSONEncoder().encode(pattern))
        #expect(decoded == pattern)
        #expect(!decoded.isEmpty)
    }
}
