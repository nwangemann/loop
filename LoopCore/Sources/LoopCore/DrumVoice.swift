import Foundation

/// One drum pad's sound, made as it plays. `render` runs on the audio thread: it allocates
/// nothing, and a hit always starts from the same state (phases at zero, the same noise), so
/// the same hit gives the same samples every time.
public struct DrumVoice: Sendable {
    public static let maxPartials = 6
    /// Below this an envelope counts as silent.
    static let floor = 0.0005
    private static let attackSeconds = 0.001
    private static let burstDecay = 0.008
    private static let chokeSeconds = 0.002

    public let patch: DrumPatch
    private let sampleRate: Double
    private let noiseSeed: UInt32
    private let partialSteps: [Double]
    private let toneCoefficient: Double
    private let noiseCoefficient: Double
    private let burstCoefficient: Double
    private let pitchCoefficient: Double
    private let chokeCoefficient: Double
    private let attackFrames: Double
    private let burstFrames: Int

    public private(set) var isSounding = false
    private var age = 0
    private var gain = 0.0
    private var toneEnvelope = 0.0
    private var noiseEnvelope = 0.0
    /// 1 at the start of the hit, falling to 0 as the pitch reaches `endHz`.
    private var sweep = 0.0
    private var burstsLeft = 0
    private var phase = 0.0
    private var partialPhases: [Double]
    private var seed: UInt32 = 0
    private var filter: PlayFilter
    /// Under 1 once choked: a quick fade in place of a click.
    private var fade = 1.0
    private var choked = false

    /// `pad` only varies the noise, so two pads with one patch do not sound identical.
    public init(patch: DrumPatch, pad: Int = 0, sampleRate: Double = PlayTiming.sampleRate) {
        self.patch = patch
        self.sampleRate = sampleRate
        noiseSeed = 12_345 &+ UInt32(truncatingIfNeeded: pad) &* 7919
        partialSteps = patch.partials.prefix(Self.maxPartials).map { $0 / sampleRate }
        partialPhases = [Double](repeating: 0, count: partialSteps.count)
        func coefficient(_ seconds: Double) -> Double { exp(-1 / (max(seconds, 0.0001) * sampleRate)) }
        toneCoefficient = coefficient(patch.toneDecay)
        noiseCoefficient = coefficient(patch.noiseDecay)
        burstCoefficient = coefficient(Self.burstDecay)
        pitchCoefficient = coefficient(patch.pitchTime)
        chokeCoefficient = coefficient(Self.chokeSeconds)
        attackFrames = Self.attackSeconds * sampleRate
        burstFrames = max(1, Int(patch.burstGap * sampleRate))
        filter = PlayFilter(mode: patch.filter, cutoff: patch.cutoff, q: patch.q, sampleRate: sampleRate)
    }

    /// Start the sound from its beginning, at a loudness from the velocity (1 to 127).
    public mutating func trigger(velocity: UInt8) {
        isSounding = true
        age = 0
        gain = pow(Double(min(max(velocity, 1), 127)) / 127, 1.5)
        toneEnvelope = 1
        noiseEnvelope = 1
        sweep = 1
        burstsLeft = max(0, patch.bursts - 1)
        phase = 0
        for index in partialPhases.indices { partialPhases[index] = 0 }
        seed = noiseSeed
        filter.reset()
        fade = 1
        choked = false
    }

    /// Fade out over a few milliseconds: a closed hat cutting an open one.
    public mutating func choke() {
        if isSounding { choked = true }
    }

    /// Add the next `buffer.count` frames of the sound to `buffer`.
    public mutating func render(into buffer: UnsafeMutableBufferPointer<Float>) {
        guard isSounding, let output = buffer.baseAddress else { return }
        // Plain `while` loops over raw pointers: an unoptimised build runs these many times
        // faster than ranges and array subscripts, and debug builds must keep up with real time.
        // The patch's numbers are read once: reading a field of `patch` inside the loop copies
        // the whole patch, name and all, in an unoptimised build.
        let shape = patch.tone
        let toneLevel = patch.toneLevel, noiseLevel = patch.noiseLevel
        let filterTone = patch.filterTone, drive = patch.drive
        let startHz = patch.startHz, endHz = patch.endHz
        let scale = patch.level * gain
        let hasTone = shape != .none && toneLevel > 0
        let hasNoise = noiseLevel > 0
        let partials = partialSteps.count
        let partialScale = 1 / Double(partials > 0 ? partials : 1)
        let count = buffer.count
        var frame = 0
        while frame < count {
            defer { frame += 1 }
            var tone = 0.0
            if hasTone {
                switch shape {
                case .none:
                    break
                case .sine:
                    tone = sin(2 * .pi * phase)
                    phase += (endHz + (startHz - endHz) * sweep) / sampleRate
                    if phase >= 1 { phase -= 1 }
                    sweep *= pitchCoefficient
                case .triangle:
                    tone = 4 * abs(phase - 0.5) - 1
                    phase += (endHz + (startHz - endHz) * sweep) / sampleRate
                    if phase >= 1 { phase -= 1 }
                    sweep *= pitchCoefficient
                case .squares:
                    partialPhases.withUnsafeMutableBufferPointer { phases in
                        partialSteps.withUnsafeBufferPointer { steps in
                            let phases = phases.baseAddress!, steps = steps.baseAddress!
                            var index = 0
                            while index < partials {
                                let phase = phases[index]
                                tone += phase < 0.5 ? 1 : -1
                                let next = phase + steps[index]
                                phases[index] = next >= 1 ? next - 1 : next
                                index += 1
                            }
                        }
                    }
                    tone *= partialScale
                }
                tone *= toneEnvelope * toneLevel
                toneEnvelope *= toneCoefficient
            }

            var noise = 0.0
            if hasNoise {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                noise = (Double(seed >> 8) / 8_388_608 - 1) * noiseEnvelope * noiseLevel
                if burstsLeft > 0 {
                    noiseEnvelope *= burstCoefficient
                    if (age + 1) % burstFrames == 0 {
                        burstsLeft -= 1
                        noiseEnvelope = 1
                    }
                } else {
                    noiseEnvelope *= noiseCoefficient
                }
            }

            let mixed = filterTone ? filter.process(tone + noise) : tone + filter.process(noise)
            let ramp = Double(age + 1) / attackFrames
            let attack = ramp < 1 ? ramp : 1
            output[frame] += Float(tanh(drive * mixed) * scale * attack * fade)
            age += 1

            if choked {
                fade *= chokeCoefficient
                if fade < Self.floor {
                    isSounding = false
                    return
                }
            }
            let toneDone = !hasTone || toneEnvelope < Self.floor
            let noiseDone = !hasNoise || (burstsLeft == 0 && noiseEnvelope < Self.floor)
            if toneDone && noiseDone {
                isSounding = false
                return
            }
        }
    }
}
