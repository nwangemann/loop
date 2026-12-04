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

/// `bars` bars of the app's demo input (`DemoSource`): a chord a bar at 120 BPM, struck on every
/// beat, starting on the first beat.
func demoLoop(bars: Int, sampleRate: Double, progression: DemoSource.Progression = .pop) -> Audio {
    let samples = DemoSource.samples(seconds: Double(bars) * DemoSource.bar, sampleRate: sampleRate, progression: progression)
    return Audio(samples: samples, sampleRate: sampleRate)
}
