import Foundation
import os

/// The most recent stretch of microphone audio, kept while the player decides where a loop
/// starts and ends. The audio thread appends; the main thread asks for the stretch between two
/// moments. Times are seconds on whatever clock the caller stamps chunks with.
///
/// The store is a ring allocated once, at its full size: appending copies the chunk in and never
/// allocates or moves the audio already held, so the audio thread does a fixed, small amount of
/// work under the lock whatever the buffer holds.
public final class CaptureBuffer: Sendable {
    private struct State {
        var ring: [Float]
        /// Samples appended since the first chunk. Sample `n` (counted from the first chunk) is
        /// at `ring[n % capacity]` while `n >= written - capacity`.
        var written = 0
        /// Clock time of the first chunk's first sample.
        var origin: Double?
    }

    public let sampleRate: Double
    /// Samples held at most.
    public let capacity: Int
    private let state: OSAllocatedUnfairLock<State>

    /// Keeps the last `seconds` of audio.
    public init(sampleRate: Double, seconds: Double = 120) {
        self.sampleRate = sampleRate
        let capacity = max(1, Int(seconds * sampleRate))
        self.capacity = capacity
        state = OSAllocatedUnfairLock(initialState: State(ring: [Float](repeating: 0, count: capacity)))
    }

    /// Append a chunk whose first sample was captured at `time`. The first chunk sets the clock;
    /// later chunks are taken to follow on without a gap.
    public func append(_ chunk: UnsafeBufferPointer<Float>, at time: Double) {
        guard let source = chunk.baseAddress, !chunk.isEmpty else { return }
        let capacity = capacity
        // Unchecked because the pointer is not Sendable; it is only read here, under the lock.
        state.withLockUnchecked { state in
            if state.origin == nil { state.origin = time }
            // A chunk longer than the ring leaves only its newest samples.
            let skipped = max(0, chunk.count - capacity)
            let count = chunk.count - skipped
            let start = (state.written + skipped) % capacity
            let head = min(count, capacity - start)
            state.ring.withUnsafeMutableBufferPointer { ring in
                ring.baseAddress!.advanced(by: start).update(from: source + skipped, count: head)
                if head < count {
                    ring.baseAddress!.update(from: source + skipped + head, count: count - head)
                }
            }
            state.written += chunk.count
        }
    }

    public func append(_ chunk: [Float], at time: Double) {
        chunk.withUnsafeBufferPointer { append($0, at: time) }
    }

    /// The audio from `lead` seconds before `start` to `end`, with the offset of `start` inside
    /// it in seconds; the lead is shortened when that much is not held. Nil when the stretch is
    /// not (or no longer) in the buffer.
    public func audio(from start: Double, to end: Double, lead: Double = 0.1) -> (samples: [Float], offset: Double)? {
        let capacity = capacity
        let sampleRate = sampleRate
        return state.withLock { state in
            guard let origin = state.origin, end > start else { return nil }
            let oldest = max(0, state.written - capacity)
            let first = Int(((start - origin) * sampleRate).rounded())
            let last = Int(((end - origin) * sampleRate).rounded())
            guard first >= oldest, last <= state.written, last > first else { return nil }
            let from = max(oldest, first - Int(lead * sampleRate))

            let count = last - from
            let begin = from % capacity
            let head = min(count, capacity - begin)
            var samples = [Float]()
            samples.reserveCapacity(count)
            samples.append(contentsOf: state.ring[begin..<(begin + head)])
            if head < count { samples.append(contentsOf: state.ring[0..<(count - head)]) }
            return (samples, Double(first - from) / sampleRate)
        }
    }

    /// Seconds of audio held.
    public var duration: Double {
        let capacity = capacity
        return state.withLock { Double(min($0.written, capacity)) / sampleRate }
    }

    /// Forget everything held. The ring stays allocated.
    public func clear() {
        state.withLock { state in
            state.written = 0
            state.origin = nil
        }
    }
}
