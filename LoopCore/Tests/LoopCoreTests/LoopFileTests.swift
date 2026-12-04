import Foundation
import Testing

@testable import LoopCore

@Suite struct LoopFileTests {
    /// A loop written and read back is the same loop: every sample, and the rate.
    @Test(arguments: [44_100.0, 48_000.0])
    func roundTripIsExact(rate: Double) throws {
        let loop = Audio(
            samples: (0..<12_345).map { Float(sin(Double($0) * 0.021) * 0.8) + Float($0 % 7) * 1e-7 },
            sampleRate: rate)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("loop-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        try LoopFile.write(loop, to: url)
        let read = try LoopFile.read(url)

        #expect(read.sampleRate == rate)
        #expect(read.samples.count == loop.samples.count)
        #expect(read.samples == loop.samples)
    }

    /// Writing over a file replaces it.
    @Test func overwrites() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("loop-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try LoopFile.write(Audio(samples: [Float](repeating: 0.5, count: 1000), sampleRate: 48_000), to: url)
        try LoopFile.write(Audio(samples: [0.1, 0.2, 0.3], sampleRate: 48_000), to: url)
        #expect(try LoopFile.read(url).samples == [0.1, 0.2, 0.3])
    }
}
