import Foundation
import os

/// The most recent stretch of microphone audio, kept while the player decides where a loop
/// starts and ends. The audio thread appends; the main thread asks for the stretch between two
/// moments. Times are seconds on whatever clock the caller stamps chunks with.
public final class CaptureBuffer: Sendable {
    private struct State {
        var samples: [Float] = []
        /// Index, since the first chunk, of `samples[0]`.
        var base = 0
        /// Clock time of sample 0.
        var origin: Double?
    }

    public let sampleRate: Double
    private let capacity: Int
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Keeps the last `seconds` of audio.
    public init(sampleRate: Double, seconds: Double = 120) {
        self.sampleRate = sampleRate
        capacity = max(1, Int(seconds * sampleRate))
    }

    /// Append a chunk whose first sample was captured at `time`. The first chunk sets the clock;
    /// later chunks are taken to follow on without a gap.
    public func append(_ chunk: UnsafeBufferPointer<Float>, at time: Double) {
        // Unchecked because the pointer is not Sendable; it is only read here, under the lock.
        state.withLockUnchecked { state in
            if state.origin == nil { state.origin = time }
            state.samples.append(contentsOf: chunk)
            // Drop the oldest half-capacity at a time, so trimming is rare.
            if state.samples.count > capacity + capacity / 2 {
                let excess = state.samples.count - capacity
                state.samples.removeFirst(excess)
                state.base += excess
            }
        }
    }

    public func append(_ chunk: [Float], at time: Double) {
        chunk.withUnsafeBufferPointer { append($0, at: time) }
    }

    /// The audio from `lead` seconds before `start` to `end`, with the offset of `start` inside
    /// it in seconds; the lead is shortened when that much is not held. Nil when the stretch is
    /// not (or no longer) in the buffer.
    public func audio(from start: Double, to end: Double, lead: Double = 0.1) -> (samples: [Float], offset: Double)? {
        state.withLock { state in
            guard let origin = state.origin, end > start else { return nil }
            let first = Int(((start - origin) * sampleRate).rounded()) - state.base
            let last = Int(((end - origin) * sampleRate).rounded()) - state.base
            guard first >= 0, last <= state.samples.count, last > first else { return nil }
            let from = max(0, first - Int(lead * sampleRate))
            return (Array(state.samples[from..<last]), Double(first - from) / sampleRate)
        }
    }

    /// Seconds of audio held.
    public var duration: Double {
        state.withLock { Double($0.samples.count) / sampleRate }
    }

    public func clear() {
        state.withLock { $0 = State() }
    }
}
