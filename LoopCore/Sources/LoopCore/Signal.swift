import Accelerate
import Foundation

/// Mono audio at its sample rate.
public struct Audio: Sendable, Equatable {
    public var samples: [Float]
    public var sampleRate: Double

    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    /// Length in seconds.
    public var duration: Double { Double(samples.count) / sampleRate }
}

/// Twelve-bin pitch-class energy over time: `values` holds 12 numbers per frame, C first.
public struct Chromagram: Sendable, Equatable {
    public let values: [Double]
    /// Seconds between frame centres.
    public let hop: Double

    public var frameCount: Int { values.count / 12 }
}

/// How much new energy arrives at each moment, one value per frame (mean 0, deviation 1).
public struct OnsetEnvelope: Sendable, Equatable {
    public let values: [Double]
    /// Seconds between values.
    public let hop: Double
}

/// What the loop analysis reads from the sound: the chromagram and onset envelope of the loop
/// played `Signal.loopCopies` times end to end, and the loop's length in seconds.
public struct LoopFeatures: Sendable, Equatable {
    public let length: Double
    public let chroma: Chromagram
    public let onsets: OnsetEnvelope
}

/// The signal half of the loop analysis. It computes the same numbers as soundscape's
/// `downsample`, `chromagram` and `onsetEnvelope` (same frames, hops and scaling), with
/// Accelerate doing the arithmetic; the parity tests hold the two together.
public enum Signal {
    /// Highest sample rate the analysis works at.
    public static let analysisMaxRate = 12_000.0
    /// The loop is analysed as the middle of this many copies played end to end.
    public static let loopCopies = 3

    /// The features of a loop: bring one copy down to the analysis rate (the filter wrapping
    /// across the seam, as it would between copies), tile it, then take the
    /// chromagram and the onset envelope.
    public static func loopFeatures(_ loop: Audio) -> LoopFeatures {
        let copy = downsample(loop, wrap: true)
        var tiled: [Float] = []
        tiled.reserveCapacity(loopCopies * copy.samples.count)
        for _ in 0..<loopCopies { tiled.append(contentsOf: copy.samples) }
        let low = Audio(samples: tiled, sampleRate: copy.sampleRate)
        return LoopFeatures(length: loop.duration, chroma: chromagram(low), onsets: onsetEnvelope(low))
    }

    // MARK: Downsampling

    /// Downsample by the smallest whole factor that brings the rate to `maxRate` or below, after
    /// a Blackman-windowed sinc low-pass. Audio already slow enough is returned unchanged. With
    /// `wrap`, the audio is one period of a repeating signal and the filter reads past each end
    /// into the other; otherwise it reads silence there.
    public static func downsample(_ audio: Audio, maxRate: Double = analysisMaxRate, wrap: Bool = false) -> Audio {
        let whole = max(1, Int((audio.sampleRate / maxRate).rounded(.up)))
        if whole == 1 { return audio }
        let taps = lowPassTaps(cutoff: 0.45 / Double(whole), length: 16 * whole + 1)
        let half = (taps.count - 1) / 2
        let count = audio.samples.count / whole
        guard count > 0 else { return Audio(samples: [], sampleRate: audio.sampleRate / Double(whole)) }

        // Zeros either side, so the filter reads silence beyond the ends; or, wrapping, the
        // samples from the other end.
        let n = audio.samples.count
        var padded = [Double](repeating: 0, count: n + 2 * half)
        padded.withUnsafeMutableBufferPointer { destination in
            vDSP_vspdp(audio.samples, 1, destination.baseAddress! + half, 1, vDSP_Length(n))
        }
        if wrap {
            for k in 0..<half {
                padded[half - 1 - k] = Double(audio.samples[((n - 1 - k) % n + n) % n])
                padded[half + n + k] = Double(audio.samples[k % n])
            }
        }
        var filtered = [Double](repeating: 0, count: count)
        vDSP_desampD(padded, vDSP_Stride(whole), taps, &filtered, vDSP_Length(count), vDSP_Length(taps.count))
        var output = [Float](repeating: 0, count: count)
        vDSP_vdpsp(filtered, 1, &output, 1, vDSP_Length(count))
        return Audio(samples: output, sampleRate: audio.sampleRate / Double(whole))
    }

    /// Blackman-windowed sinc low-pass; `cutoff` is a fraction of the sample rate (0–0.5).
    static func lowPassTaps(cutoff: Double, length: Int) -> [Double] {
        let middle = Double(length - 1) / 2
        var taps = (0..<length).map { i -> Double in
            let x = Double(i) - middle
            let sinc = x == 0 ? 2 * cutoff : sin(2 * .pi * cutoff * x) / (.pi * x)
            let phase = 2 * Double.pi * Double(i) / Double(length - 1)
            return sinc * (0.42 - 0.5 * cos(phase) + 0.08 * cos(2 * phase))
        }
        let sum = taps.reduce(0, +)
        for i in taps.indices { taps[i] /= sum }
        return taps
    }

    // MARK: Chromagram

    /// Notes folded into the chroma: C2 to B6.
    private static let lowestNote = 36
    private static let highestNote = 95
    private static let chromaFrameSeconds = 0.34
    private static let chromaOverlap = 4

    /// The chromagram of audio already at the analysis rate: Hann frames of about 0.34 s every
    /// quarter frame; each note adds the square root of its spectral energy to its pitch class.
    public static func chromagram(_ audio: Audio) -> Chromagram {
        let size = 1 << Int(log2(chromaFrameSeconds * audio.sampleRate).rounded())
        let hop = size / chromaOverlap
        let spectrum = Spectrum(size: size)
        let binHz = audio.sampleRate / Double(size)
        let frequency = { (midi: Double) in 440 * pow(2, (midi - 69) / 12) }
        let notes = (lowestNote...highestNote).map { midi -> (pc: Int, low: Int, high: Int) in
            let low = Int((frequency(Double(midi) - 0.5) / binHz).rounded(.up))
            let high = Int((frequency(Double(midi) + 0.5) / binHz).rounded(.down))
            let nearest = Int((frequency(Double(midi)) / binHz).rounded())
            return (midi % 12, min(low, nearest), min(max(high, nearest), size / 2))
        }

        let samples = audio.samples.map(Double.init)
        let count = max(1, Int((Double(samples.count) / Double(hop)).rounded(.up)))
        var values = [Double](repeating: 0, count: 12 * count)
        for frame in 0..<count {
            let magnitudes = spectrum.magnitudes(of: samples, from: frame * hop - size / 2)
            for note in notes where note.low <= note.high {
                var energy = 0.0
                for bin in note.low...note.high { energy += magnitudes[bin] * magnitudes[bin] }
                values[12 * frame + note.pc] += energy.squareRoot()
            }
        }
        return Chromagram(values: values, hop: Double(hop) / audio.sampleRate)
    }

    // MARK: Onsets

    private static let onsetFrame = 512
    private static let onsetHop = 128
    private static let detrendSeconds = 1.0

    /// Onset strength of audio already at the analysis rate, by spectral flux: the summed rise of
    /// each log-magnitude bin since the previous frame, with a 1 s moving average removed and
    /// scaled to unit deviation.
    public static func onsetEnvelope(_ audio: Audio) -> OnsetEnvelope {
        let spectrum = Spectrum(size: onsetFrame)
        let bins = onsetFrame / 2 + 1
        let samples = audio.samples.map(Double.init)
        let count = max(1, Int((Double(samples.count) / Double(onsetHop)).rounded(.up)))
        var flux = [Double](repeating: 0, count: count)
        var previous = [Double](repeating: 0, count: bins)
        for frame in 0..<count {
            let magnitudes = spectrum.magnitudes(of: samples, from: frame * onsetHop - onsetFrame / 2)
            var rise = 0.0
            for bin in 1..<bins {
                let level = log1p(1000 * magnitudes[bin])
                if frame > 0 { rise += max(0, level - previous[bin]) }
                previous[bin] = level
            }
            flux[frame] = rise
        }

        let hop = Double(onsetHop) / audio.sampleRate
        let half = max(1, Int((detrendSeconds / hop / 2).rounded()))
        var prefix = [Double](repeating: 0, count: count + 1)
        for i in 0..<count { prefix[i + 1] = prefix[i] + flux[i] }
        var values = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let from = max(0, i - half)
            let to = min(count, i + half + 1)
            values[i] = flux[i] - (prefix[to] - prefix[from]) / Double(to - from)
        }
        let deviation = (values.reduce(0) { $0 + $1 * $1 } / Double(count)).squareRoot()
        if deviation > 1e-12 { for i in 0..<count { values[i] /= deviation } }
        return OnsetEnvelope(values: values, hop: hop)
    }
}

/// Magnitude spectra of Hann-windowed frames of one power-of-two size.
final class Spectrum {
    let size: Int
    private let setup: vDSP_DFT_SetupD
    private let window: [Double]
    private var real: [Double]
    private var imaginary: [Double]
    private var outReal: [Double]
    private var outImaginary: [Double]
    private var magnitude: [Double]

    init(size: Int) {
        precondition(size >= 16 && size & (size - 1) == 0, "frame size must be a power of two")
        self.size = size
        setup = vDSP_DFT_zop_CreateSetupD(nil, vDSP_Length(size), .FORWARD)!
        // Periodic Hann.
        window = (0..<size).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(size)) }
        real = [Double](repeating: 0, count: size)
        imaginary = [Double](repeating: 0, count: size)
        outReal = [Double](repeating: 0, count: size)
        outImaginary = [Double](repeating: 0, count: size)
        magnitude = [Double](repeating: 0, count: size / 2 + 1)
    }

    deinit { vDSP_DFT_DestroySetupD(setup) }

    /// Magnitudes of bins 0…size/2 for `samples[start ..< start + size]` times the window;
    /// samples outside the array count as zero. The result is valid until the next call.
    func magnitudes(of samples: [Double], from start: Int) -> [Double] {
        let first = max(0, start)
        let last = min(samples.count, start + size)
        vDSP_vclrD(&real, 1, vDSP_Length(size))
        if last > first {
            samples.withUnsafeBufferPointer { source in
                window.withUnsafeBufferPointer { hann in
                    vDSP_vmulD(
                        source.baseAddress! + first, 1,
                        hann.baseAddress! + (first - start), 1,
                        &real[first - start], 1,
                        vDSP_Length(last - first))
                }
            }
        }
        vDSP_DFT_ExecuteD(setup, real, imaginary, &outReal, &outImaginary)
        outReal.withUnsafeMutableBufferPointer { re in
            outImaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPDoubleSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_zvabsD(&split, 1, &magnitude, 1, vDSP_Length(size / 2 + 1))
            }
        }
        return magnitude
    }
}
