import Foundation
import Testing

@testable import LoopCore

@Suite struct BackingPitchTests {
    private static let rate = 48_000.0

    private func sine(_ hertz: Double, frames: Int = 48_000) -> [Float] {
        (0..<frames).map { Float(sin(2 * .pi * hertz * Double($0) / Self.rate)) * 0.5 }
    }

    /// Cycles in a second of a plain tone, counted by its upward crossings of zero.
    private func cycles(_ samples: [Float]) -> Int {
        var count = 0
        for index in 1..<samples.count where samples[index - 1] < 0 && samples[index] >= 0 { count += 1 }
        return count
    }

    /// An octave up doubles the pitch, a fifth down is two thirds of it, and the length stays.
    @Test(arguments: [(12, 440.0), (-12, 110.0), (7, 329.63), (-5, 164.81)])
    func itMovesThePitchAndKeepsTheLength(semitones: Int, hertz: Double) throws {
        let out = try BackingPitch.shifted(sine(220), sampleRate: Self.rate, semitones: semitones)
        #expect(out.count == 48_000)
        #expect(abs(Double(cycles(out)) - hertz) < hertz * 0.02)
        #expect(out.allSatisfy { abs($0) <= 1 })
        #expect(out.contains { abs($0) > 0.25 })
    }

    @Test func nothingToDoGivesTheSamplesBack() throws {
        let loop = sine(220)
        #expect(try BackingPitch.shifted(loop, sampleRate: Self.rate, semitones: 0) == loop)
        #expect(try BackingPitch.shifted([], sampleRate: Self.rate, semitones: 3).isEmpty)
    }

    /// A note in the loop's second quarter is still there afterwards: the result is not late by
    /// the pitch unit's delay, so it stays on the pattern's beats.
    @Test func whatIsPlayedStaysWhereItWas() throws {
        var loop = [Float](repeating: 0, count: 96_000)
        for index in 24_000..<48_000 { loop[index] = Float(sin(2 * .pi * 220 * Double(index) / Self.rate)) * 0.5 }
        let out = try BackingPitch.shifted(loop, sampleRate: Self.rate, semitones: 3)
        func energy(_ range: Range<Int>) -> Float { range.reduce(0) { $0 + out[$1] * out[$1] } }
        let inside = energy(24_000..<48_000)
        let total = energy(0..<96_000)
        #expect(total > 100)
        #expect(inside / total > 0.9)
        // The edges are where they were, within a few milliseconds.
        #expect(energy(20_000..<23_000) / total < 0.02)
        #expect(energy(49_000..<52_000) / total < 0.02)
    }

    /// The same loop and the same shift make the same samples, so a render can be repeated.
    @Test func itIsTheSameEveryTime() throws {
        let loop = sine(220, frames: 30_000)
        let first = try BackingPitch.shifted(loop, sampleRate: Self.rate, semitones: 2)
        #expect(try BackingPitch.shifted(loop, sampleRate: Self.rate, semitones: 2) == first)
    }
}
