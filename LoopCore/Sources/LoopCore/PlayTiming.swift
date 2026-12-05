/// Where the steps of a pattern fall, in whole frames of audio. Every step starts on a frame
/// worked out from the start of the loop, not from the step before, so rounding never adds up
/// and the loop is the same length every time round.
public struct PlayTiming: Sendable, Equatable {
    /// The rate the play engine renders at; the audio engine converts for other hardware.
    public static let sampleRate = 48_000.0

    public let stepCount: Int
    /// Frames in one step. Not whole at most tempos.
    public let framesPerStep: Double
    /// Frames in the loop.
    public let loopFrames: Int
    /// Steps each odd step is delayed by; 0 when a beat has an odd number of steps.
    public let swing: Double

    public init(tempo: Double, meter: Meter, bars: Int, swing: Double = 0, sampleRate: Double = PlayTiming.sampleRate) {
        stepCount = bars * meter.stepsPerBar
        framesPerStep = sampleRate * 60 / (tempo * Double(meter.stepsPerBeat))
        loopFrames = Int((Double(stepCount) * framesPerStep).rounded())
        self.swing = meter.stepsPerBeat.isMultiple(of: 2) ? swing : 0
    }

    /// The frame of the loop on which step `step` sounds.
    public func triggerFrame(_ step: Int) -> Int {
        let delay = step.isMultiple(of: 2) ? 0 : swing
        return Int(((Double(step) + delay) * framesPerStep).rounded())
    }
}
