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

/// Eight drum sounds, one for each pad. Every kit keeps the same order (kick, snare, closed and
/// open hat, clap, two toms, one more), so a loop still makes sense when its kit is changed.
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

    /// Shorter and harder: a kick with a click, a bright snare, clipped hats, a rim shot.
    public static let tight = DrumKit(
        name: "Tight",
        pads: [
            DrumPatch(
                name: "Kick", tone: .sine, startHz: 210, endHz: 56, pitchTime: 0.02, toneDecay: 0.16, toneLevel: 1,
                noiseLevel: 0.3, noiseDecay: 0.003, filter: .lowPass, cutoff: 5000, drive: 2.2, level: 0.9),
            DrumPatch(
                name: "Snare", tone: .triangle, startHz: 300, endHz: 210, pitchTime: 0.012, toneDecay: 0.06,
                toneLevel: 0.45, noiseLevel: 0.9, noiseDecay: 0.1, filter: .highPass, cutoff: 2200, drive: 1.5,
                level: 0.7),
            DrumPatch(
                name: "Closed hat", tone: .squares, partials: hatPartials, toneDecay: 0.022, toneLevel: 0.4,
                noiseLevel: 0.6, noiseDecay: 0.02, filter: .highPass, cutoff: 9000, filterTone: true, level: 0.45,
                choke: 1),
            DrumPatch(
                name: "Open hat", tone: .squares, partials: hatPartials, toneDecay: 0.2, toneLevel: 0.4,
                noiseLevel: 0.6, noiseDecay: 0.18, filter: .highPass, cutoff: 9000, filterTone: true, level: 0.45,
                choke: 1),
            DrumPatch(
                name: "Clap", noiseLevel: 1, noiseDecay: 0.07, bursts: 4, burstGap: 0.009, filter: .bandPass,
                cutoff: 1500, q: 1.8, drive: 1.5, level: 0.65),
            DrumPatch(
                name: "Low tom", tone: .sine, startHz: 170, endHz: 100, pitchTime: 0.03, toneDecay: 0.16,
                toneLevel: 0.9, noiseLevel: 0.1, noiseDecay: 0.008, filter: .lowPass, cutoff: 5000, drive: 1.5,
                level: 0.7),
            DrumPatch(
                name: "High tom", tone: .sine, startHz: 290, endHz: 180, pitchTime: 0.03, toneDecay: 0.13,
                toneLevel: 0.9, noiseLevel: 0.1, noiseDecay: 0.008, filter: .lowPass, cutoff: 5000, drive: 1.5,
                level: 0.7),
            DrumPatch(
                name: "Rim", tone: .triangle, startHz: 1750, endHz: 1700, pitchTime: 0.005, toneDecay: 0.012,
                toneLevel: 0.8, noiseLevel: 0.4, noiseDecay: 0.006, filter: .bandPass, cutoff: 2400, q: 1.2,
                drive: 1.4, level: 0.55),
        ])

    /// Long and low: a kick that booms, a soft snare, dull hats, a clave.
    public static let deep = DrumKit(
        name: "Deep",
        pads: [
            DrumPatch(
                name: "Kick", tone: .sine, startHz: 105, endHz: 41, pitchTime: 0.06, toneDecay: 0.55, toneLevel: 1,
                noiseLevel: 0.05, noiseDecay: 0.003, filter: .lowPass, cutoff: 2000, drive: 1.2, level: 0.9),
            DrumPatch(
                name: "Snare", tone: .sine, startHz: 200, endHz: 165, pitchTime: 0.03, toneDecay: 0.12,
                toneLevel: 0.7, noiseLevel: 0.6, noiseDecay: 0.2, filter: .bandPass, cutoff: 2600, q: 0.6, drive: 1,
                level: 0.7),
            DrumPatch(
                name: "Closed hat", tone: .squares, partials: hatPartials, toneDecay: 0.05, toneLevel: 0.3,
                noiseLevel: 0.7, noiseDecay: 0.05, filter: .bandPass, cutoff: 8000, q: 1, filterTone: true,
                level: 0.4, choke: 1),
            DrumPatch(
                name: "Open hat", tone: .squares, partials: hatPartials, toneDecay: 0.45, toneLevel: 0.3,
                noiseLevel: 0.7, noiseDecay: 0.42, filter: .bandPass, cutoff: 8000, q: 1, filterTone: true,
                level: 0.4, choke: 1),
            DrumPatch(
                name: "Clap", noiseLevel: 1, noiseDecay: 0.18, bursts: 3, burstGap: 0.014, filter: .bandPass,
                cutoff: 900, q: 1.1, drive: 1.1, level: 0.6),
            DrumPatch(
                name: "Low tom", tone: .sine, startHz: 95, endHz: 62, pitchTime: 0.08, toneDecay: 0.4,
                toneLevel: 1, noiseLevel: 0.03, noiseDecay: 0.01, filter: .lowPass, cutoff: 3000, drive: 1.1,
                level: 0.7),
            DrumPatch(
                name: "High tom", tone: .sine, startHz: 160, endHz: 110, pitchTime: 0.08, toneDecay: 0.32,
                toneLevel: 1, noiseLevel: 0.03, noiseDecay: 0.01, filter: .lowPass, cutoff: 3000, drive: 1.1,
                level: 0.7),
            DrumPatch(
                name: "Clave", tone: .sine, startHz: 2500, endHz: 2450, pitchTime: 0.004, toneDecay: 0.03,
                toneLevel: 1, noiseLevel: 0.1, noiseDecay: 0.002, filter: .highPass, cutoff: 1200, drive: 1.2,
                level: 0.5),
        ])

    /// Six square waves at ratios with no common harmonic, raised two octaves.
    private static let hatPartials = [205.3, 304.4, 369.6, 522.7, 540, 800].map { $0 * 4 }

    /// New kits go at the end: a saved pattern keeps its kit by its place here.
    public static let all = [classic, tight, deep]
}
