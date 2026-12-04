import Foundation
import LoopCore

/// What soundscape's own code computes from the fixture loop (see `scripts/make-fixtures.ts`).
struct Expected: Decodable {
    struct Downsampled: Decodable {
        let sampleRate: Double
        let length: Int
        let head: [Double]
    }
    struct Chroma: Decodable {
        let hop: Double
        let frames: [[Double]]
    }
    struct Onsets: Decodable {
        let hop: Double
        let values: [Double]
    }
    struct Analysis: Decodable {
        struct Chord: Decodable {
            let start: Double
            let end: Double
        }
        struct Key: Decodable {
            let tonic: Int
            let mode: String
        }
        struct Numeral: Decodable { let numeral: String }
        let tempo: Double
        let chords: [Chord]
        let keys: [Key]
        let numerals: [Numeral]
        let beats: [Double]
        let downbeats: [Double]
    }
    let sampleRate: Double
    let copies: Int
    let downsampled: Downsampled
    let chroma: Chroma
    let onsets: Onsets
    let analysis: Analysis

    static let shared: Expected = {
        let url = Bundle.module.url(forResource: "expected", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONDecoder().decode(Expected.self, from: Data(contentsOf: url))
    }()
}

/// The fixture loop: C – G – Am – F, a bar each at 120 BPM, 8 seconds at 44.1 kHz.
let fixtureLoop: Audio = {
    let url = Bundle.module.url(forResource: "loop-44100", withExtension: "f32", subdirectory: "Fixtures")!
    let data = try! Data(contentsOf: url)
    let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    return Audio(samples: samples, sampleRate: Expected.shared.sampleRate)
}()

/// A loop of `bars` bars at 120 BPM, a struck major triad per bar walking round the fifths.
func strummedLoop(bars: Int, sampleRate: Double) -> Audio {
    let beat = Int(sampleRate / 2)
    var samples = [Float](repeating: 0, count: bars * 4 * beat)
    for i in samples.indices {
        let root = (i / (4 * beat)) * 7 % 12
        let t = Double(i % beat) / sampleRate
        var value = 0.0
        for midi in [48 + root, 64 + root, 67 + root] {
            value += sin(2 * .pi * 440 * pow(2, Double(midi - 69) / 12) * t)
        }
        samples[i] = Float(value / 3 * exp(-4 * t))
    }
    return Audio(samples: samples, sampleRate: sampleRate)
}
