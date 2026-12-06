import AVFAudio
import Synchronization

/// Where the play engine was at the start of its latest render. The main thread works out from
/// it what is being heard now: the ring's playhead, and the step a tap belongs to.
public struct PlayClock: Sendable, Equatable {
    /// Host-clock seconds of the render's first frame.
    public var hostSeconds = 0.0
    /// Frames into the loop of that first frame.
    public var frame = 0
    public var loopFrames = 1
    public var framesPerStep = 1.0
    public var isPlaying = false
    public var loopCount = 0
    /// The scene the loop was playing then, which after a change of scene is not the one on
    /// screen until the loop next starts.
    public var scene = 0

    public init() {}

    /// Frames into the loop of the sound leaving the speaker at host time `time`, which left
    /// the engine `outputLatency` seconds earlier. 0 while stopped.
    public func heardFrame(
        at time: Double, outputLatency: Double, sampleRate: Double = PlayTiming.sampleRate
    ) -> Double {
        guard isPlaying, loopFrames > 0 else { return 0 }
        let length = Double(loopFrames)
        let heard = (Double(frame) + (time - hostSeconds - outputLatency) * sampleRate)
            .truncatingRemainder(dividingBy: length)
        return heard < 0 ? heard + length : heard
    }
}

/// The play engine as the audio thread and the main thread share it.
///
/// The audio thread never waits. It takes the engine only if it is free (it always is, except
/// during a `load`, when it renders silence for that one buffer), takes the queued commands
/// only if the main thread is not in the middle of adding one (else they wait a buffer), and
/// publishes the clock only if nobody is reading it. The main thread's locks are held for a
/// few instructions each.
public final class PlayRenderer: Sendable {
    /// Commands that can wait for one render.
    public static let queueCapacity = 512

    private struct Queue {
        var items = [PlayCommand](repeating: .allNotesOff, count: PlayRenderer.queueCapacity)
        var count = 0
    }

    /// Repeats the engine played, waiting for the main thread to collect them.
    private struct Played {
        var items = [PlayGenerated](
            repeating: PlayGenerated(track: 0, step: 0, hit: Hit(note: 0)), count: PlayRenderer.playedCapacity)
        var count = 0
    }

    /// Repeated notes kept until collected; with nobody collecting, later ones are dropped.
    public static let playedCapacity = 256

    private let engine: Mutex<PlayEngine>
    private let played = Mutex(Played())
    private let queue = Mutex(Queue())
    private let latest = Mutex(PlayClock())

    public init(pattern: PlayPattern = PlayPattern()) {
        engine = Mutex(PlayEngine(pattern: pattern))
    }

    // MARK: Main thread

    /// Queue a change for the next render. False when the queue is full and it was dropped.
    @discardableResult
    public func send(_ command: PlayCommand) -> Bool {
        queue.withLock { queue in
            guard queue.count < Self.queueCapacity else { return false }
            queue.items[queue.count] = command
            queue.count += 1
            return true
        }
    }

    /// Replace the whole pattern. A render that falls during it is silent, so this is for
    /// changes of structure; everything else goes through `send`.
    public func load(_ pattern: PlayPattern) {
        engine.withLock { $0.load(pattern) }
    }

    /// Play a loop of audio under the pattern, or none for an empty array. Like `load`, a
    /// render that falls during it is silent.
    public func loadBacking(_ samples: [Float]) {
        // The old loop is let go here, on this thread, not when the audio thread next renders.
        var old: [Float] = []
        engine.withLock { engine in
            old = engine.takeBacking()
            engine.setBacking(samples)
        }
        old.removeAll()
    }

    /// The engine's position at its latest render.
    public func clock() -> PlayClock {
        latest.withLock { $0 }
    }

    /// The notes the engine's repeats have played since the last call, oldest first.
    public func takeGenerated() -> [PlayGenerated] {
        played.withLock { played in
            guard played.count > 0 else { return [] }
            defer { played.count = 0 }
            return Array(played.items[0..<played.count])
        }
    }

    // MARK: Audio thread

    /// Fill both buffers with the next frames, whose first leaves at `hostSeconds`.
    public func render(
        left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>, hostSeconds: Double
    ) {
        let rendered: Bool? = engine.withLockIfAvailable { engine in
            queue.withLockIfAvailable { queue in
                for index in 0..<queue.count { engine.apply(queue.items[index]) }
                queue.count = 0
            }
            var clock = PlayClock()
            clock.hostSeconds = hostSeconds
            clock.frame = engine.frame
            clock.loopFrames = engine.timing.loopFrames
            clock.framesPerStep = engine.timing.framesPerStep
            clock.isPlaying = engine.isPlaying
            clock.loopCount = engine.loopCount
            clock.scene = engine.playScene
            engine.render(left: left, right: right)
            latest.withLockIfAvailable { $0 = clock }
            // Hand over the repeats just played. If the main thread is collecting at this very
            // moment they wait in the engine for the next render.
            if engine.generatedCount > 0 {
                played.withLockIfAvailable { played in
                    var index = 0
                    while index < engine.generatedCount, played.count < Self.playedCapacity {
                        played.items[played.count] = engine.generated(index)
                        played.count += 1
                        index += 1
                    }
                    engine.forgetGenerated()
                }
            }
            return true
        }
        if rendered == nil {
            for index in left.indices { left[index] = 0 }
            for index in right.indices { right[index] = 0 }
        }
    }

    /// Two channels at the engine's own rate; the audio engine converts for the hardware.
    public static var format: AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: PlayTiming.sampleRate, channels: 2)!
    }

    /// A node that plays this renderer. Connect it with `PlayRenderer.format`.
    public func sourceNode() -> AVAudioSourceNode {
        AVAudioSourceNode(format: Self.format, renderBlock: Self.block(for: self))
    }

    /// The block runs on the audio thread, so it is built outside any actor.
    private nonisolated static func block(for renderer: PlayRenderer) -> AVAudioSourceNodeRenderBlock {
        { _, timestamp, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let frames = Int(frameCount)
            guard buffers.count >= 2,
                let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
            else { return kAudioUnitErr_FormatNotSupported }
            renderer.render(
                left: UnsafeMutableBufferPointer(start: left, count: frames),
                right: UnsafeMutableBufferPointer(start: right, count: frames),
                hostSeconds: AVAudioTime.seconds(forHostTime: timestamp.pointee.mHostTime))
            return noErr
        }
    }
}
