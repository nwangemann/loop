import Foundation
import Observation

/// What `LoopReading` asks of the theory: soundscape's analysis, as `LoopAnalyzer` runs it.
/// Tests stand in for it to control when each run finishes.
public protocol LoopTheory: Sendable {
    func analyze(
        _ features: LoopFeatures, beats: Int?, beatsPerBar: Int?, corrections: Corrections
    ) async throws -> LoopAnalysis
    func chordNames(in key: Corrections.KeyChoice) async throws -> [ChordName]
}

extension LoopAnalyzer: LoopTheory {}

/// The reading of the loop that is playing: its features, the analysis shown, the other tempo
/// readings, the player's corrections and the chord names for its key.
///
/// Every request (a new loop, a reading chosen, a key or chord set) is queued behind the one
/// before, so runs finish in the order they were asked for. A request that a newer one has
/// superseded before it starts is skipped, and the result of one superseded while it ran is
/// dropped: the latest request wins. Corrections are kept by this type and applied on every run,
/// so a chord fix holds when the loop is read at another tempo.
///
/// It does not save anything: `onResult` hands over each result worth keeping.
@MainActor
@Observable
public final class LoopReading {
    /// A reading of the loop's length the player asked for.
    public struct Reading: Sendable, Equatable {
        public let beats: Int
        public let beatsPerBar: Int?

        public init(beats: Int, beatsPerBar: Int?) {
            self.beats = beats
            self.beatsPerBar = beatsPerBar
        }
    }

    /// The analysis shown.
    public private(set) var analysis: LoopAnalysis?
    /// Every reading of the loop's length, best first. soundscape lists them only when it chooses
    /// the beat count itself, so these come from the first pass and stay when one is chosen.
    public private(set) var readings: [LoopAnalysis.TempoCandidate] = []
    /// The player's key and chords, applied on every run.
    public private(set) var corrections = Corrections()
    /// Every chord the player can set, spelled for the shown key.
    public private(set) var chordNames: [ChordName] = []
    /// How long the loop's first reading took (features and theory), in milliseconds.
    public private(set) var milliseconds: Int?
    /// Requests queued or running; the controls that make more wait while this is true.
    public var isWorking: Bool { inFlight > 0 }

    /// Called with each shown result worth keeping, and the corrections it was read with. When a
    /// loop opens as a given reading, only that pass is reported, not the pass that lists the
    /// readings.
    @ObservationIgnored public var onResult: (@MainActor (LoopAnalysis, Corrections) -> Void)?
    /// Called when a current run fails. Nothing more is shown for the loop.
    @ObservationIgnored public var onFailure: (@MainActor (any Error) -> Void)?

    @ObservationIgnored private let theory: any LoopTheory
    @ObservationIgnored private let measure: @Sendable (Audio) -> LoopFeatures
    @ObservationIgnored private var features: LoopFeatures?
    /// The reading the player chose, or nil to keep the one shown.
    @ObservationIgnored private var wanted: Reading?
    /// Counts the loops read and cleared: work on a loop that has since gone is dropped.
    @ObservationIgnored private var generation = 0
    /// Id of the newest request.
    @ObservationIgnored private var latest = 0
    /// The newest request's task; each request waits for the one before.
    @ObservationIgnored private var tail: Task<Void, Never>?
    private var inFlight = 0

    /// `features` computes a loop's signal features off the main actor; tests may pass a stub.
    public init(
        theory: any LoopTheory,
        features: @escaping @Sendable (Audio) -> LoopFeatures = Signal.loopFeatures
    ) {
        self.theory = theory
        measure = features
    }

    /// Forget the loop: what is queued or running for it is dropped when it finishes.
    public func clear() {
        generation += 1
        latest += 1
        analysis = nil
        readings = []
        corrections = Corrections()
        chordNames = []
        milliseconds = nil
        features = nil
        wanted = nil
    }

    /// Read a new loop, in place of any before. The first pass lets the analysis choose (which
    /// lists the readings); with `reading` a second pass reads it as that, and only that pass is
    /// shown and reported.
    public func read(_ loop: Audio, as reading: Reading? = nil, corrections: Corrections = Corrections()) {
        clear()
        self.corrections = corrections
        wanted = reading
        let generation = generation
        let measure = measure
        let clock = ContinuousClock()
        let started = clock.now
        enqueue { [self] id in
            let features = await Task.detached(priority: .userInitiated) { measure(loop) }.value
            guard self.generation == generation else { return }
            self.features = features
            guard let first = await run(features, as: nil, generation: generation) else { return }
            readings = first.result.tempoCandidates
            if let reading {
                guard let second = await run(features, as: reading, generation: generation) else { return }
                await show(second, id: id, generation: generation)
            } else {
                await show(first, id: id, generation: generation)
            }
            if self.generation == generation {
                milliseconds = Int((clock.now - started) / .milliseconds(1))
            }
        }
    }

    /// Read the loop as twice or half as many beats: the tempo doubles or halves.
    public func scaleBeats(by factor: Double) {
        guard let analysis, let beats = analysis.beatCount(scaledBy: factor) else { return }
        wanted = Reading(beats: beats, beatsPerBar: analysis.beatsPerBar)
        rerun()
    }

    /// Whether the loop can be read at `factor` times its beats (see `LoopAnalysis.beatCount`).
    public func canScaleBeats(by factor: Double) -> Bool {
        analysis?.beatCount(scaledBy: factor) != nil
    }

    /// Read the loop as one of its other readings.
    public func choose(_ reading: LoopAnalysis.TempoCandidate) {
        wanted = Reading(beats: reading.beats, beatsPerBar: reading.beatsPerBar)
        rerun()
    }

    /// Whether the loop is shown as `reading` now.
    public func isCurrent(_ reading: LoopAnalysis.TempoCandidate) -> Bool {
        analysis?.beats?.count == reading.beats && analysis?.beatsPerBar == reading.beatsPerBar
    }

    /// Set the loop's key (nil goes back to the detected one) and read it again.
    public func setKey(_ choice: Corrections.KeyChoice?) {
        guard corrections.key != choice else { return }
        corrections.key = choice
        rerun()
    }

    /// Set the chord at `index` (nil for "no chord") and read the loop again. The fix is kept by
    /// the time in the middle of the chord, so it holds when the loop is read at another tempo.
    public func setChord(_ index: Int, to chord: LoopAnalysis.Chord.Value?) {
        guard let span = analysis?.chords?[index] else { return }
        var fixes = corrections.chords.filter { !(span.start <= $0.time && $0.time < span.end) }
        fixes.append(.init(time: (span.start + span.end) / 2, root: chord?.root, quality: chord?.quality))
        corrections.chords = fixes
        rerun()
    }

    /// Go back to the detected chord at `index`.
    public func resetChord(_ index: Int) {
        guard let span = analysis?.chords?[index] else { return }
        corrections.chords.removeAll { span.start <= $0.time && $0.time < span.end }
        rerun()
    }

    /// The chord the player can set with `root` and `quality`, named for the shown key.
    public func chordName(root: Int, quality: String) -> String? {
        chordNames.first { $0.root == root && $0.quality == quality }?.name
    }

    /// Wait until every request made so far has finished (for tests and callers that need the
    /// settled state).
    public func settled() async {
        while let tail {
            await tail.value
            if self.tail == tail { return }
        }
    }

    /// Run the analysis again with the corrections, as the wanted reading or else the one shown.
    private func rerun() {
        enqueue { [self] id in
            // A newer request is queued and will read everything this one would.
            guard id == latest, let features else { return }
            let generation = generation
            let reading = wanted ?? analysis.flatMap { shown in
                shown.beats.map { Reading(beats: $0.count, beatsPerBar: shown.beatsPerBar) }
            }
            guard let run = await run(features, as: reading, generation: generation) else { return }
            await show(run, id: id, generation: generation)
        }
    }

    private struct Run {
        let result: LoopAnalysis
        let corrections: Corrections
    }

    /// One pass of the theory with the current corrections; nil when it failed or the loop has
    /// gone meanwhile.
    private func run(_ features: LoopFeatures, as reading: Reading?, generation: Int) async -> Run? {
        let corrections = corrections
        do {
            let result = try await theory.analyze(
                features, beats: reading?.beats, beatsPerBar: reading?.beatsPerBar, corrections: corrections)
            guard self.generation == generation else { return nil }
            return Run(result: result, corrections: corrections)
        } catch {
            guard self.generation == generation else { return nil }
            clear()
            onFailure?(error)
            return nil
        }
    }

    /// Show a result unless a newer request superseded it, report it, and name the chords for its
    /// key.
    private func show(_ run: Run, id: Int, generation: Int) async {
        guard id == latest, self.generation == generation else { return }
        analysis = run.result
        onResult?(run.result, run.corrections)
        guard let key = run.result.keys?.first else { return }
        if let names = try? await theory.chordNames(in: .init(tonic: key.tonic, mode: key.mode)),
            id == latest, self.generation == generation
        {
            chordNames = names
        }
    }

    private func enqueue(_ work: @escaping @MainActor (_ id: Int) async -> Void) {
        latest += 1
        let id = latest
        inFlight += 1
        let previous = tail
        tail = Task { [self] in
            await previous?.value
            await work(id)
            inFlight -= 1
        }
    }
}
