import AVFAudio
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
    /// Work on the loop's features or theory is under way; the controls that start more wait.
    var isAnalysing: Bool { analysesInFlight > 0 }
    /// Every reading of the loop's length, best first. soundscape lists them only when it chooses
    /// the beat count itself, so these come from the first analysis and stay when one is chosen.
    private(set) var readings: [LoopAnalysis.TempoCandidate] = []
    /// Length of the loop in seconds.
    private(set) var loopLength = 0.0
    /// How long the last analysis took, in milliseconds.
    private(set) var analysisMilliseconds: Int?
    /// The player's key and chords, applied on every analysis of this loop.
    private(set) var corrections = Corrections()
    /// Every key the player can choose, named by the analysis script.
    private(set) var keyNames: [KeyName] = []
    /// Every chord the player can set, spelled for the loop's key by the analysis script.
    private(set) var chordNames: [ChordName] = []
    /// The saved record of the loop that is playing, once saved. Later corrections and readings
    /// are written to it.
    private(set) var savedLoop: SavedLoop?
    /// Saved loops; nil when the store could not be opened.
    let library: LoopLibrary?
    /// A problem worth saying that does not stop the loop, such as a save that failed. Shown in
    /// place of the prompt until the next tap.
    private(set) var notice: String?

    let usesDemoInput: Bool
    private let engine: LoopEngine
    private var analyzer: LoopAnalyzer?
    private var features: LoopFeatures?
    /// The loop that is playing, to save.
    private var loop: Audio?
    /// Counts the loops started and cleared, so work on a loop that has since been replaced is
    /// dropped instead of landing on the new one (or on its saved record).
    private var generation = 0
    /// Analyses started and not yet finished, for `isAnalysing`.
    private var analysesInFlight = 0
    private var recordingStart = 0.0
    /// Audio has started at least once; breaks before that are ignored.
    private var prepared = false
    /// `prepare()` is running, so a second tap or the screen coming back does not start another.
    private var isPreparing = false
    /// Start-up stopped because the microphone is not allowed: the screen offers Settings.
    private(set) var microphoneDenied = false
    /// Audio is stopped for the background and waits for the screen to come back.
    private(set) var isSuspended = false
    /// A media services reset came while suspended: the engine is rebuilt when the screen returns.
    private var needsRebuild = false
    /// Tasks that turn interruptions and media services resets into `audioBroke`,
    /// `audioReturned` and `audioReset`.
    private var watchers: [Task<Void, Never>] = []
    /// The task that watches the engine's route changes; replaced with the engine.
    private var routeWatcher: Task<Void, Never>?

    init(
        usesDemoInput: Bool = UserDefaults.standard.bool(forKey: "demoInput"),
        demoBars: Int = UserDefaults.standard.integer(forKey: "demoBars"),
        demoProgression: DemoSource.Progression =
            UserDefaults.standard.string(forKey: "demoProgression").flatMap { DemoSource.Progression(rawValue: $0) } ?? .pop,
        mutesPlayback: Bool = UserDefaults.standard.bool(forKey: "mutePlayback"),
        library: LoopLibrary? = LoopLibrary.open()
    ) {
        self.usesDemoInput = usesDemoInput
        self.library = library
        engine = LoopEngine(
            source: usesDemoInput ? .demo : .microphone, demoBars: demoBars, demoProgression: demoProgression,
            mutesPlayback: mutesPlayback)
    }

    /// Start listening as soon as the screen appears, so the first tap has audio behind it.
    func prepare() async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        do {
            try await engine.prepare()
            microphoneDenied = false
        } catch LoopEngine.Failure.microphoneDenied {
            Log.audio.notice("Microphone permission denied")
            microphoneDenied = true
            phase = .failed("Loop needs the microphone. Allow it in Settings, then come back.")
            return
        } catch {
            Log.audio.error("Audio engine did not start: \(error, privacy: .public)")
            phase = .failed("The audio could not start. Close other audio apps and try again.")
            return
        }
        if analyzer == nil {
            do {
                let analyzer = try LoopAnalyzer()
                keyNames = try await analyzer.keyNames()
                // Kept only once it answers, so a retry after a failure starts it afresh.
                self.analyzer = analyzer
            } catch {
                // Without the script nothing can be read; the app is broken, not the audio.
                Log.analysis.fault("Analysis script did not load: \(error, privacy: .public)")
                phase = .failed("The analysis could not start. Reinstall Loop if this persists.")
                return
            }
        }
        if !prepared {
            prepared = true
            watchBreaks()
        }
    }

    /// Start-up failed and nothing can be recorded: try it again, and say so only if it fails again.
    private func retryPrepare() {
        guard !isPreparing else { return }
        Task {
            await prepare()
            if prepared { phase = .idle }
        }
    }

    /// The main button.
    func tap() {
        notice = nil
        switch phase {
        case .idle:
            recordingStart = engine.now()
            phase = .recording(since: Date())
        case .recording:
            closeLoop(at: engine.now())
        case .failed where !prepared:
            retryPrepare()
        case .looping, .failed:
            clear()
        }
    }

    func clear() {
        engine.stop()
        generation += 1
        analysis = nil
        readings = []
        corrections = Corrections()
        features = nil
        loop = nil
        savedLoop = nil
        analysisMilliseconds = nil
        notice = nil
        phase = .idle
    }

    private func closeLoop(at end: Double) {
        do {
            let loop = try engine.cutLoop(from: recordingStart, to: end)
            start(loop)
            analyse(loop)
        } catch {
            Log.audio.notice("No loop between the taps: \(error, privacy: .public)")
            phase = .failed("That loop was too short to hear. Tap to try again.")
        }
    }

    private func start(_ loop: Audio) {
        engine.play(loop)
        self.loop = loop
        generation += 1
        loopLength = loop.duration
        phase = .looping
    }

    /// Work out the loop's features, then read it: first letting the analysis choose (which lists
    /// the readings), then, when `reading` is given, as that reading.
    private func analyse(_ loop: Audio, reading: (beats: Int, beatsPerBar: Int?)? = nil) {
        analysesInFlight += 1
        let generation = generation
        Task {
            defer { analysesInFlight -= 1 }
            let clock = ContinuousClock()
            let started = clock.now
            let features = await Task.detached(priority: .userInitiated) { Signal.loopFeatures(loop) }.value
            guard self.generation == generation else { return }
            self.features = features
            // When a reading follows, this pass only lists the readings: the saved record is
            // written once, by the pass that is shown.
            await runAnalysis(beats: nil, beatsPerBar: nil, persists: reading == nil)
            if let reading { await runAnalysis(beats: reading.beats, beatsPerBar: reading.beatsPerBar) }
            guard self.generation == generation else { return }
            let elapsed = clock.now - started
            analysisMilliseconds = Int(elapsed / .milliseconds(1))
        }
    }

    /// Read the loop as twice or half as many beats: the tempo doubles or halves.
    func scaleBeats(by factor: Double) {
        guard let scaled = analysis?.beatCount(scaledBy: factor) else { return }
        let beatsPerBar = analysis?.beatsPerBar
        Task { await runAnalysis(beats: scaled, beatsPerBar: beatsPerBar) }
    }

    /// Whether the loop can be read at `factor` times its beats (see `LoopAnalysis.beatCount`).
    func canScaleBeats(by factor: Double) -> Bool {
        analysis?.beatCount(scaledBy: factor) != nil
    }

    /// Set the loop's key (nil goes back to the detected one) and read the loop again at its
    /// current tempo.
    func setKey(_ choice: Corrections.KeyChoice?) {
        guard corrections.key != choice else { return }
        corrections.key = choice
        reread()
    }

    /// Set the chord at `index` (nil for "no chord") and read the loop again. The fix is kept by
    /// the time in the middle of the chord, so it holds when the loop is read at another tempo.
    func setChord(_ index: Int, to chord: LoopAnalysis.Chord.Value?) {
        guard let span = analysis?.chords?[index] else { return }
        var fixes = corrections.chords.filter { !(span.start <= $0.time && $0.time < span.end) }
        fixes.append(.init(time: (span.start + span.end) / 2, root: chord?.root, quality: chord?.quality))
        corrections.chords = fixes
        reread()
    }

    /// Go back to the detected chord at `index`.
    func resetChord(_ index: Int) {
        guard let span = analysis?.chords?[index] else { return }
        corrections.chords.removeAll { span.start <= $0.time && $0.time < span.end }
        reread()
    }

    /// The chord the player can set with `root` and `quality`, named for the loop's key.
    func chordName(root: Int, quality: String) -> String? {
        chordNames.first { $0.root == root && $0.quality == quality }?.name
    }

    /// Run the analysis again at the current tempo reading, with the corrections.
    private func reread() {
        let beats = analysis?.beats?.count
        let beatsPerBar = analysis?.beatsPerBar
        Task { await runAnalysis(beats: beats, beatsPerBar: beatsPerBar) }
    }

    /// Read the loop as one of its other readings.
    func choose(_ reading: LoopAnalysis.TempoCandidate) {
        Task { await runAnalysis(beats: reading.beats, beatsPerBar: reading.beatsPerBar) }
    }

    /// Whether the loop is being read as `reading` now.
    func isCurrent(_ reading: LoopAnalysis.TempoCandidate) -> Bool {
        analysis?.beats?.count == reading.beats && analysis?.beatsPerBar == reading.beatsPerBar
    }

    /// Read the loop with the corrections and show the result. With `persists`, the result is
    /// written to the saved record, if the loop is saved.
    private func runAnalysis(beats: Int?, beatsPerBar: Int?, persists: Bool = true) async {
        guard let features, let analyzer, phase == .looping else { return }
        let generation = generation
        analysesInFlight += 1
        defer { analysesInFlight -= 1 }
        do {
            let result = try await analyzer.analyze(
                features, beats: beats, beatsPerBar: beatsPerBar, corrections: corrections)
            // The loop may have been cleared or replaced while the script ran: a result for the
            // old one must not show, nor be written to the new loop's saved record.
            guard phase == .looping, self.generation == generation else { return }
            analysis = result
            if beats == nil { readings = result.tempoCandidates }
            if persists, let savedLoop, let library {
                savedLoop.update(from: result, corrections: corrections)
                do {
                    try library.commit()
                    Log.library.debug("Saved loop updated with \(result.beats?.count ?? 0) beats")
                } catch {
                    notice = "Your latest changes to this loop could not be saved."
                }
            }
            if let key = result.keys?.first {
                do {
                    let names = try await analyzer.chordNames(in: .init(tonic: key.tonic, mode: key.mode))
                    if self.generation == generation { chordNames = names }
                } catch {
                    Log.analysis.error("Chord names failed for \(key.name, privacy: .public): \(error, privacy: .public)")
                }
            }
        } catch {
            guard self.generation == generation else { return }
            Log.analysis.error("Analysis failed: \(error, privacy: .public)")
            phase = .failed("The loop could not be analysed. Tap to try again.")
        }
    }

    /// Keep the playing loop, with its reading and corrections.
    func save() {
        guard savedLoop == nil, let loop, let analysis, let library else { return }
        do {
            savedLoop = try library.save(loop, analysis: analysis, corrections: corrections)
            notice = nil
        } catch {
            // The loop plays on: the player can try Save again.
            notice = "The loop could not be saved. Try again."
        }
    }

    /// Play a saved loop in place of whatever plays, and read it as it was last read.
    func open(_ saved: SavedLoop) {
        guard let library else { return }
        let audio: Audio
        do {
            audio = try library.audio(of: saved)
        } catch {
            notice = "That loop's audio could not be read."
            return
        }
        clear()
        corrections = saved.savedCorrections
        savedLoop = saved
        start(audio)
        analyse(audio, reading: saved.beats.map { ($0, saved.beatsPerBar) })
    }

    /// Give a saved loop the player's name, or with nothing typed put it back to its default.
    func rename(_ saved: SavedLoop, to text: String) {
        guard let library else { return }
        let name = LoopName.cleaned(text)
        guard name != saved.name else { return }
        saved.name = name
        do {
            try library.commit()
        } catch {
            notice = "The new name could not be saved."
        }
    }

    /// Remove a saved loop and its audio. A loop that is playing goes on playing, unsaved.
    func delete(_ saved: SavedLoop) {
        if savedLoop == saved { savedLoop = nil }
        library?.delete(saved)
    }

    /// The audio stopped: an interruption, a route change or the background. A recording in
    /// progress is lost (its audio has a gap, and may change sample rate); a playing loop stays
    /// and comes back with the audio.
    func audioBroke() {
        guard prepared else { return }
        if case .recording = phase {
            phase = .failed("Recording was interrupted. Tap to start again.")
        }
    }

    /// The audio may run again: listen anew and play the loop from its start. Waits for the
    /// screen when the app is in the background.
    func audioReturned() {
        guard prepared, !isSuspended else { return }
        do {
            try engine.resume()
        } catch {
            Log.audio.error("Audio engine did not restart: \(error, privacy: .public)")
            phase = .failed("The audio could not start. Close other audio apps and try again.")
        }
    }

    /// The media services were reset (the system's audio server restarted): every audio object
    /// is gone. A recording is lost as in any break; a playing loop comes back on a new engine.
    func audioReset() {
        guard prepared else { return }
        audioBroke()
        guard !isSuspended else {
            needsRebuild = true
            return
        }
        rebuildEngine()
    }

    private func rebuildEngine() {
        needsRebuild = false
        do {
            try engine.rebuild()
            Log.audio.notice("Audio engine rebuilt after a media services reset")
        } catch {
            Log.audio.error("Audio engine did not rebuild: \(error, privacy: .public)")
            phase = .failed("The audio could not start. Close other audio apps and try again.")
        }
        watchRoutes()
    }

    /// The app went to the background: stop all audio.
    func suspend() {
        guard prepared else { return }
        engine.suspend()
        isSuspended = true
    }

    /// The screen is back after `suspend()`.
    func unsuspend() {
        if !prepared, case .failed = phase {
            // Back from Settings, perhaps with the microphone allowed.
            retryPrepare()
            return
        }
        guard isSuspended else { return }
        isSuspended = false
        if needsRebuild { rebuildEngine() } else { audioReturned() }
    }

    private func watchBreaks() {
        let center = NotificationCenter.default
        watchers.append(Task { [weak self] in
            // `Notification` is not Sendable: reduce it to a Bool inside the sequence.
            let interruptions = center.notifications(named: AVAudioSession.interruptionNotification)
                .compactMap { note -> Bool? in
                    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                        let type = AVAudioSession.InterruptionType(rawValue: raw)
                    else { return nil }
                    return type == .began
                }
            for await began in interruptions {
                if began { self?.audioBroke() } else { self?.audioReturned() }
            }
        })
        watchers.append(Task { [weak self] in
            for await _ in center.notifications(named: AVAudioSession.mediaServicesWereLostNotification).map({ _ in () }) {
                self?.audioBroke()
            }
        })
        watchers.append(Task { [weak self] in
            for await _ in center.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in () }) {
                self?.audioReset()
            }
        })
        watchRoutes()
    }

    /// Watch the current engine's route changes, replacing the watcher of the one before.
    private func watchRoutes() {
        routeWatcher?.cancel()
        let changes = engine.configurationChanges()
        routeWatcher = Task { [weak self] in
            for await _ in changes {
                self?.audioBroke()
                self?.audioReturned()
            }
        }
    }

    /// Seconds into the loop being heard now, on the audio engine's clock (0 before it plays).
    func position() -> Double {
        engine.position() ?? 0
    }
}
