import Foundation

/// One synth sound as numbers: an oscillator (optionally doubled a few cents apart, optionally
/// with a second an octave away) through a low-pass filter that opens with each note, shaped by
/// an attack, decay, sustain and release. With `fmRatio` set the oscillator is instead a sine
/// whose phase a second sine moves (two-operator FM): bells and electric pianos, which the
/// filter cannot make from a saw.
public struct SynthPatch: Sendable, Equatable {
    public enum Wave: Sendable, Equatable {
        case saw, square, triangle, sine
        /// White noise, the same at every note: the filter gives it what pitch it has.
        case noise
    }

    public var name: String
    public var wave = Wave.saw
    /// A second copy of the oscillator, the two this many cents apart and centred on the note,
    /// so the pair is in tune. 0 is none.
    public var detuneCents = 0.0
    /// A second oscillator `extraOctave` octaves away, at `extraLevel`. Level 0 is none.
    public var extraWave = Wave.sine
    public var extraOctave = -1
    public var extraLevel = 0.0
    /// The modulating sine's frequency as a multiple of the note's; above 0 the main oscillator
    /// is FM and `wave` and `detuneCents` are not used. Whole numbers are harmonic (a reed, a
    /// tine); others are not (a bell).
    public var fmRatio = 0.0
    /// How far the modulator moves the carrier's phase at the note's start, in radians: the
    /// brightness. A softer note gets less, and a high note is held to what fits under half the
    /// sample rate.
    public var fmIndex = 0.0
    /// Seconds for the index to fall from `fmIndex` towards `fmSustain` of it (0 to 1).
    public var fmDecay = 0.2
    public var fmSustain = 0.0
    /// The filter's resting cutoff in Hz, and its resonance.
    public var cutoff = 2000.0
    public var q = 0.7
    /// Octaves the cutoff starts above rest on each note, falling back over `filterDecay` seconds.
    public var filterOctaves = 0.0
    public var filterDecay = 0.2
    /// Seconds, except `sustain`, which is a level from 0 to 1.
    public var attack = 0.005
    public var decay = 0.2
    public var sustain = 0.7
    public var release = 0.2
    public var level = 0.35
    /// A texture: a sound to hold and sweep, played from the surface that moves its filter and
    /// not from the pads.
    public var isTexture = false
    /// The colour the screen draws the sound in is its family's.
    public var family = SoundFamily.keys

    /// New patches go at the end: a saved pattern keeps its patch by its place here.
    public static let all = [
        SynthPatch(
            name: "Pluck", wave: .saw, cutoff: 900, q: 1.2, filterOctaves: 3, filterDecay: 0.18, attack: 0.002,
            decay: 0.25, sustain: 0, release: 0.15),
        SynthPatch(
            name: "Bass", wave: .square, extraWave: .sine, extraOctave: -1, extraLevel: 0.6, cutoff: 400, q: 1,
            filterOctaves: 2, filterDecay: 0.15, attack: 0.003, decay: 0.2, sustain: 0.6, release: 0.1, level: 0.45,
            family: .bass),
        SynthPatch(
            name: "Lead", wave: .saw, detuneCents: 8, cutoff: 2500, q: 1.5, filterOctaves: 1, filterDecay: 0.3,
            attack: 0.005, decay: 0.3, sustain: 0.8, release: 0.2, family: .lead),
        SynthPatch(
            name: "Pad", wave: .saw, detuneCents: 12, cutoff: 1500, q: 0.8, filterOctaves: 0.5, filterDecay: 1,
            attack: 0.4, decay: 0.5, sustain: 0.8, release: 0.8, level: 0.3, family: .pad),
        SynthPatch(
            name: "Keys", wave: .triangle, extraWave: .sine, extraOctave: 1, extraLevel: 0.3, cutoff: 3000, q: 0.7,
            filterOctaves: 1, filterDecay: 0.4, attack: 0.002, decay: 0.6, sustain: 0.2, release: 0.3, level: 0.45),
        SynthPatch(
            name: "Sub", wave: .sine, extraWave: .triangle, extraOctave: 1, extraLevel: 0.15, cutoff: 900, q: 0.7,
            attack: 0.004, decay: 0.3, sustain: 0.85, release: 0.12, level: 0.5, family: .bass),
        SynthPatch(
            name: "Organ", wave: .square, extraWave: .sine, extraOctave: 1, extraLevel: 0.5, cutoff: 2200, q: 0.7,
            attack: 0.004, decay: 0.1, sustain: 1, release: 0.06, level: 0.3),
        SynthPatch(
            name: "Strings", wave: .saw, detuneCents: 18, cutoff: 2800, q: 0.6, filterOctaves: 0.3,
            filterDecay: 0.8, attack: 0.15, decay: 0.4, sustain: 0.85, release: 0.5, level: 0.3, family: .pad),
        SynthPatch(
            name: "E-piano", fmRatio: 1, fmIndex: 1.6, fmDecay: 0.15, fmSustain: 0.2, cutoff: 9000, q: 0.7,
            attack: 0.002, decay: 0.9, sustain: 0.15, release: 0.25, level: 0.4),
        SynthPatch(
            name: "Bell", fmRatio: 3.5, fmIndex: 2, fmDecay: 0.25, fmSustain: 0.1, cutoff: 12_000, q: 0.7,
            attack: 0.001, decay: 1.4, sustain: 0, release: 0.9, level: 0.35, family: .lead),
        SynthPatch(
            name: "Wind", wave: .noise, cutoff: 700, q: 2.5, attack: 0.5, decay: 0.5, sustain: 1, release: 1.2,
            level: 0.25, isTexture: true, family: .texture),
        SynthPatch(
            name: "Drone", wave: .saw, detuneCents: 10, extraWave: .saw, extraOctave: -1, extraLevel: 0.35,
            cutoff: 500, q: 1.5, attack: 0.8, decay: 1, sustain: 0.9, release: 1.5, level: 0.28, isTexture: true,
            family: .texture),
    ]
}

/// One note of a synth layer, made as it plays. Like `DrumVoice`, `render` runs on the audio
/// thread, allocates nothing, and starts every note from the same state, so a note is the same
/// samples every time.
public struct SynthVoice: Sendable {
    public static let voicesPerTrack = 6
    static let floor = 0.0005
    /// Frames between filter retunes: the cutoff moves slowly, and `tan` is not free.
    private static let retuneEvery = 32
    private static let chokeSeconds = 0.002
    private static let noiseSeed: UInt32 = 22_222

    private enum Stage: Sendable {
        case attack, decay, release
    }

    private let sampleRate: Double
    private let wave: SynthPatch.Wave
    private let extraWave: SynthPatch.Wave
    private let detuneRatio: Double
    private let extraRatio: Double
    private let extraLevel: Double
    private let mixScale: Double
    private let cutoff: Double
    private let q: Double
    private let filterOctaves: Double
    private let sustain: Double
    private let level: Double
    private let attackRate: Double
    private let decayRate: Double
    private let releaseRate: Double
    private let filterRate: Double
    private let chokeCoefficient: Double
    private let fmRatio: Double
    private let fmIndex: Double
    private let fmSustain: Double
    private let fmRate: Double

    public private(set) var isSounding = false
    /// The MIDI note sounding, or last sounded.
    public private(set) var note: UInt8 = 0
    /// Held by a finger, until `release`; false for a note the sequencer times.
    public private(set) var isHeld = false
    /// The caller's count at the trigger, to find the oldest voice.
    public private(set) var order = 0

    private var age = 0
    /// Frames until a sequenced note lets go.
    private var gateLeft = 0
    private var gain = 0.0
    private var step = 0.0
    private var phase = 0.0
    private var detunedPhase = 0.0
    private var extraPhase = 0.0
    private var modulatorPhase = 0.0
    private var noise: UInt32 = 0
    /// The note's own index: the patch's, less for a soft note, and held under the sample rate.
    private var index = 0.0
    /// 1 at the note's start, falling to 0: how far the index is above its sustain.
    private var indexEnvelope = 0.0
    private var stage = Stage.attack
    private var amplitude = 0.0
    /// 1 at the note's start, falling to 0: how far the filter is open above rest.
    private var filterEnvelope = 0.0
    private var filter: PlayFilter
    private var fade = 1.0
    private var choked = false
    /// Where the layer's motion has the filter, following the line it is given a little behind
    /// so that a jump (a finger landing on the surface) is a short glide and not a click.
    private var motionCutoff = 0.0
    private var motionResonance = 0.0
    /// The note has just begun: its first tuning takes the motion as it is, with no glide.
    private var motionIsNew = true
    /// The share of the way to the line the filter moves at each tuning.
    private static let motionGlide = 0.25

    public init(patch: SynthPatch, sampleRate: Double = PlayTiming.sampleRate) {
        self.sampleRate = sampleRate
        wave = patch.wave
        extraWave = patch.extraWave
        fmRatio = max(0, patch.fmRatio)
        fmIndex = max(0, patch.fmIndex)
        fmSustain = min(max(patch.fmSustain, 0), 1)
        detuneRatio = patch.detuneCents > 0 && patch.fmRatio <= 0 ? pow(2, patch.detuneCents / 2400) : 0
        extraLevel = max(0, patch.extraLevel)
        extraRatio = pow(2, Double(patch.extraOctave))
        mixScale = 1 / (1 + extraLevel)
        cutoff = patch.cutoff
        q = patch.q
        filterOctaves = patch.filterOctaves
        sustain = min(max(patch.sustain, 0), 1)
        level = patch.level
        func rate(_ seconds: Double) -> Double { 1 - exp(-1 / (max(seconds, 0.0005) * sampleRate)) }
        attackRate = rate(patch.attack)
        decayRate = rate(patch.decay)
        releaseRate = rate(patch.release)
        filterRate = rate(patch.filterDecay)
        fmRate = rate(patch.fmDecay)
        chokeCoefficient = exp(-1 / (Self.chokeSeconds * sampleRate))
        filter = PlayFilter(mode: .lowPass, cutoff: patch.cutoff, q: patch.q, sampleRate: sampleRate)
    }

    /// Start a note from its beginning. With `gateFrames` it lets go by itself after that many
    /// frames; without, it is held until `release`.
    public mutating func trigger(note: UInt8, velocity: UInt8, gateFrames: Int? = nil, order: Int = 0) {
        isSounding = true
        self.note = note
        self.order = order
        isHeld = gateFrames == nil
        gateLeft = gateFrames ?? 0
        age = 0
        gain = pow(Double(min(max(velocity, 1), 127)) / 127, 1.5)
        step = 440 * pow(2, (Double(note) - 69) / 12) / sampleRate
        phase = 0
        detunedPhase = 0
        extraPhase = 0
        modulatorPhase = 0
        noise = Self.noiseSeed
        if fmRatio > 0 {
            // The sidebands that matter reach `index + 1` modulator frequencies above the note.
            // Keep them under 0.45 of the sample rate, so a high note is plainer, not aliased.
            let room = (0.45 / step - 1) / fmRatio - 1
            index = min(fmIndex * (0.5 + 0.5 * gain), max(room, 0))
        }
        indexEnvelope = 1
        stage = .attack
        amplitude = 0
        filterEnvelope = 1
        filter.reset()
        fade = 1
        choked = false
        motionIsNew = true
    }

    /// Let the note go: it dies away over the patch's release.
    public mutating func release() {
        isHeld = false
        if isSounding { stage = .release }
    }

    /// Fade out over a few milliseconds.
    public mutating func choke() {
        if isSounding { choked = true }
    }

    /// Add the next `buffer.count` frames of the note to `buffer`, the filter moved as `motion`
    /// says over those frames.
    public mutating func render(into buffer: UnsafeMutableBufferPointer<Float>, motion: MotionRamp = .rest) {
        guard isSounding, let output = buffer.baseAddress else { return }
        let count = buffer.count
        let rampCutoff = motion.cutoff, rampResonance = motion.resonance
        let rampCutoffStep = motion.cutoffStep, rampResonanceStep = motion.resonanceStep
        let rampOffset = motion.offset
        let detuned = detuneRatio > 0
        let hasExtra = extraLevel > 0
        // Detuned, the pair sits either side of the note; alone, the oscillator is on it.
        let step = detuned ? step / detuneRatio : step
        let detunedStep = self.step * detuneRatio
        let extraStep = self.step * extraRatio
        let isFM = fmRatio > 0
        let isNoise = wave == .noise
        let modulatorStep = self.step * fmRatio
        let index = index, fmSustain = fmSustain, fmRate = fmRate
        let scale = level * gain * mixScale
        var frame = 0
        while frame < count {
            if age % Self.retuneEvery == 0 {
                let along = Double(rampOffset + frame)
                let wantedCutoff = min(max(rampCutoff + rampCutoffStep * along, -1), 1)
                let wantedResonance = min(max(rampResonance + rampResonanceStep * along, 0), 1)
                if motionIsNew {
                    motionIsNew = false
                    motionCutoff = wantedCutoff
                    motionResonance = wantedResonance
                } else {
                    motionCutoff += (wantedCutoff - motionCutoff) * Self.motionGlide
                    motionResonance += (wantedResonance - motionResonance) * Self.motionGlide
                }
                // At rest both terms are nothing and the patch sounds exactly as it did.
                let octaves = filterOctaves * filterEnvelope + Motion.cutoffOctaves * motionCutoff
                let sharper =
                    motionResonance == 0 ? q : min(q * pow(2, Motion.resonanceOctaves * motionResonance), Motion.maxQ)
                filter.tune(cutoff: cutoff * pow(2, octaves), q: sharper, sampleRate: sampleRate)
            }

            var sample: Double
            if isFM {
                let depth = index * (fmSustain + (1 - fmSustain) * indexEnvelope)
                sample = sin(2 * .pi * phase + depth * sin(2 * .pi * modulatorPhase))
                modulatorPhase += modulatorStep
                if modulatorPhase >= 1 { modulatorPhase -= 1 }
                indexEnvelope -= indexEnvelope * fmRate
            } else if isNoise {
                noise = noise &* 1_664_525 &+ 1_013_904_223
                sample = Double(Int32(bitPattern: noise)) / 2_147_483_648
            } else {
                sample = Self.oscillator(wave, phase, step)
            }
            phase += step
            if phase >= 1 { phase -= 1 }
            if detuned {
                sample = 0.5 * (sample + Self.oscillator(wave, detunedPhase, detunedStep))
                detunedPhase += detunedStep
                if detunedPhase >= 1 { detunedPhase -= 1 }
            }
            if hasExtra {
                sample += extraLevel * Self.oscillator(extraWave, extraPhase, extraStep)
                extraPhase += extraStep
                if extraPhase >= 1 { extraPhase -= 1 }
            }

            switch stage {
            case .attack:
                amplitude += (1.2 - amplitude) * attackRate
                if amplitude >= 1 {
                    amplitude = 1
                    stage = .decay
                }
            case .decay:
                amplitude += (sustain - amplitude) * decayRate
            case .release:
                amplitude -= amplitude * releaseRate
            }
            filterEnvelope -= filterEnvelope * filterRate

            output[frame] += Float(filter.process(sample) * amplitude * scale * fade)
            frame += 1
            age += 1

            if !isHeld, stage != .release {
                gateLeft -= 1
                if gateLeft <= 0 { stage = .release }
            }
            if choked {
                fade *= chokeCoefficient
                if fade < Self.floor {
                    isSounding = false
                    return
                }
            }
            // Dead once it has faded: in release, or decaying towards a sustain of nothing.
            if amplitude < Self.floor, stage == .release || (stage == .decay && sustain < Self.floor) {
                isSounding = false
                return
            }
        }
    }

    /// One sample of a wave at `phase` (0 to 1), `step` being the phase moved each frame. Saw and
    /// square have their jumps smoothed (polyBLEP) so high notes do not alias.
    private static func oscillator(_ wave: SynthPatch.Wave, _ phase: Double, _ step: Double) -> Double {
        switch wave {
        case .noise:
            // Made in `render`, which keeps its state; a second oscillator of noise is silent.
            return 0
        case .sine:
            return sin(2 * .pi * phase)
        case .triangle:
            return 4 * abs(phase - 0.5) - 1
        case .saw:
            return 2 * phase - 1 - blep(phase, step)
        case .square:
            let half = phase + 0.5
            return (phase < 0.5 ? 1 : -1) + blep(phase, step) - blep(half >= 1 ? half - 1 : half, step)
        }
    }

    /// The correction around a jump at phase 0, one frame wide on each side.
    private static func blep(_ phase: Double, _ step: Double) -> Double {
        if phase < step {
            let x = phase / step
            return x + x - x * x - 1
        }
        if phase > 1 - step {
            let x = (phase - 1) / step
            return x * x + x + x + 1
        }
        return 0
    }
}
