import Foundation
import LoopCore
import Observation

/// What the recorder screen shows and does: tap to start a loop, tap to close it, and the loop
/// plays while its chords, key and tempo are worked out.
@MainActor
@Observable
final class RecorderModel {
    enum Phase: Equatable {
        case idle
        case recording(since: Date)
        case looping
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var analysis: LoopAnalysis?
    private(set) var isAnalysing = false
    /// Length of the loop in seconds, and when it started playing.
    private(set) var loopLength = 0.0
    private(set) var loopStarted = Date()
    /// How long the last analysis took, in milliseconds.
    private(set) var analysisMilliseconds: Int?

    let usesDemoInput: Bool
    private let engine: LoopEngine
    private var analyzer: LoopAnalyzer?
    private var features: LoopFeatures?
    private var recordingStart = 0.0

    init(
        usesDemoInput: Bool = UserDefaults.standard.bool(forKey: "demoInput"),
        demoBars: Int = UserDefaults.standard.integer(forKey: "demoBars")
    ) {
        self.usesDemoInput = usesDemoInput
        engine = LoopEngine(source: usesDemoInput ? .demo : .microphone, demoBars: demoBars)
    }

    /// Start listening as soon as the screen appears, so the first tap has audio behind it.
    func prepare() async {
        do {
            try await engine.prepare()
            if analyzer == nil { analyzer = try LoopAnalyzer() }
        } catch LoopEngine.Failure.microphoneDenied {
            phase = .failed("Loop needs the microphone. Allow it in Settings, then come back.")
        } catch {
            phase = .failed("The audio could not start. Close other audio apps and try again.")
        }
    }

    /// The main button.
    func tap() {
        switch phase {
        case .idle:
            recordingStart = engine.now()
            phase = .recording(since: Date())
        case .recording:
            closeLoop(at: engine.now())
        case .looping, .failed:
            clear()
        }
    }

    func clear() {
        engine.stop()
        analysis = nil
        features = nil
        analysisMilliseconds = nil
        phase = .idle
    }

    private func closeLoop(at end: Double) {
        do {
            let loop = try engine.cutLoop(from: recordingStart, to: end)
            engine.play(loop)
            loopLength = loop.duration
            loopStarted = Date()
            phase = .looping
            analyse(loop)
        } catch {
            phase = .failed("That loop was too short to hear. Tap to try again.")
        }
    }

    private func analyse(_ loop: Audio) {
        isAnalysing = true
        Task {
            let clock = ContinuousClock()
            let started = clock.now
            let features = await Task.detached(priority: .userInitiated) { Signal.loopFeatures(loop) }.value
            self.features = features
            await runAnalysis(beats: nil)
            let elapsed = clock.now - started
            analysisMilliseconds = Int(elapsed / .milliseconds(1))
        }
    }

    /// Read the loop as twice or half as many beats: the tempo doubles or halves.
    func scaleBeats(by factor: Double) {
        guard let beats = analysis?.beats?.count else { return }
        let scaled = Int((Double(beats) * factor).rounded())
        guard scaled >= 1, scaled <= 128, Double(scaled) == Double(beats) * factor else { return }
        Task { await runAnalysis(beats: scaled) }
    }

    private func runAnalysis(beats: Int?) async {
        guard let features, let analyzer, phase == .looping else { return }
        isAnalysing = true
        defer { isAnalysing = false }
        do {
            let result = try await analyzer.analyze(features, beats: beats, beatsPerBar: beats == nil ? nil : analysis?.beatsPerBar)
            guard phase == .looping else { return }
            analysis = result
        } catch {
            phase = .failed("The loop could not be analysed. Tap to try again.")
        }
    }

    /// Seconds into the loop at `date`.
    func position(at date: Date) -> Double {
        guard loopLength > 0 else { return 0 }
        return date.timeIntervalSince(loopStarted).truncatingRemainder(dividingBy: loopLength)
    }
}
