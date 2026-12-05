/// One drum sound as numbers: a pitched tone that can fall in pitch, and filtered noise, each
/// with its own decay. Every pad of every kit is the same voice with a different patch.
public struct DrumPatch: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        case none
        /// Sweeps from `startHz` to `endHz`.
        case sine, triangle
        /// Square waves at `partials`, summed: the metallic sound of hats and bells.
        case squares
    }

    public var name: String
    public var tone = Tone.none
    public var startHz = 0.0
    public var endHz = 0.0
    /// Seconds for the pitch to fall most of the way from `startHz` to `endHz`.
    public var pitchTime = 0.03
    /// Frequencies of the square waves, at most `DrumVoice.maxPartials`.
    public var partials: [Double] = []
    /// Seconds for the tone to fall to 1/e.
    public var toneDecay = 0.1
    public var toneLevel = 0.0
    public var noiseLevel = 0.0
    public var noiseDecay = 0.1
    /// Noise bursts before the decay: a clap is three, the first two 8 ms long.
    public var bursts = 1
    /// Seconds between the starts of bursts.
    public var burstGap = 0.011
    public var filter = PlayFilter.Mode.lowPass
    public var cutoff = 3000.0
    public var q = 0.7
    /// The tone goes through the filter too, not only the noise.
    public var filterTone = false
    /// Gain into the soft clipper; above 1 thickens the sound.
    public var drive = 1.0
    /// Peak output, at most 1.
    public var level = 0.7
    /// A hit silences the other sounding pads with the same group. 0 is no group.
    public var choke = 0
}

/// Eight drum sounds, one for each pad.
public struct DrumKit: Sendable, Equatable {
    public static let padCount = 8

    public var name: String
    public var pads: [DrumPatch]

    /// Analogue-style drums in the manner of early drum machines.
    public static let classic = DrumKit(
        name: "Classic",
        pads: [
            DrumPatch(
                name: "Kick", tone: .sine, startHz: 150, endHz: 48, pitchTime: 0.035, toneDecay: 0.28, toneLevel: 1,
                noiseLevel: 0.15, noiseDecay: 0.004, filter: .lowPass, cutoff: 3000, drive: 1.6, level: 0.9),
            DrumPatch(
                name: "Snare", tone: .triangle, startHz: 240, endHz: 185, pitchTime: 0.02, toneDecay: 0.09,
                toneLevel: 0.5, noiseLevel: 0.8, noiseDecay: 0.14, filter: .highPass, cutoff: 1500, drive: 1.2,
                level: 0.7),
            DrumPatch(
                name: "Closed hat", tone: .squares, partials: hatPartials, toneDecay: 0.04, toneLevel: 0.5,
                noiseLevel: 0.5, noiseDecay: 0.035, filter: .highPass, cutoff: 7500, filterTone: true, level: 0.45,
                choke: 1),
            DrumPatch(
                name: "Open hat", tone: .squares, partials: hatPartials, toneDecay: 0.32, toneLevel: 0.5,
                noiseLevel: 0.5, noiseDecay: 0.30, filter: .highPass, cutoff: 7500, filterTone: true, level: 0.45,
                choke: 1),
            DrumPatch(
                name: "Clap", noiseLevel: 1, noiseDecay: 0.11, bursts: 3, burstGap: 0.011, filter: .bandPass,
                cutoff: 1100, q: 1.4, drive: 1.3, level: 0.65),
            DrumPatch(
                name: "Low tom", tone: .sine, startHz: 130, endHz: 85, pitchTime: 0.05, toneDecay: 0.25,
                toneLevel: 0.9, noiseLevel: 0.05, noiseDecay: 0.01, filter: .lowPass, cutoff: 4000, drive: 1.2,
                level: 0.7),
            DrumPatch(
                name: "High tom", tone: .sine, startHz: 220, endHz: 150, pitchTime: 0.05, toneDecay: 0.20,
                toneLevel: 0.9, noiseLevel: 0.05, noiseDecay: 0.01, filter: .lowPass, cutoff: 4000, drive: 1.2,
                level: 0.7),
            DrumPatch(
                name: "Cowbell", tone: .squares, partials: [540, 800], toneDecay: 0.12, toneLevel: 0.7,
                filter: .bandPass, cutoff: 1800, q: 1.5, filterTone: true, level: 0.45),
        ])

    /// Six square waves at ratios with no common harmonic, raised two octaves.
    private static let hatPartials = [205.3, 304.4, 369.6, 522.7, 540, 800].map { $0 * 4 }

    public static let all = [classic]
}
