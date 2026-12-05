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
    /// The reading of the playing loop (analysis, readings, corrections, reruns); set once the
    /// analysis script has loaded.
    private(set) var reading: LoopReading?
    var analysis: LoopAnalysis? { reading?.analysis }
    /// Work on the loop's features or theory is under way; the controls that start more wait.
    var isAnalysing: Bool { reading?.isWorking ?? false }
    /// Every reading of the loop's length, best first.
    var readings: [LoopAnalysis.TempoCandidate] { reading?.readings ?? [] }
    /// Length of the loop in seconds.
    private(set) var loopLength = 0.0
    /// How long the loop's first analysis took, in milliseconds.
    var analysisMilliseconds: Int? { reading?.milliseconds }
    /// The player's key and chords, applied on every analysis of this loop.
    var corrections: Corrections { reading?.corrections ?? Corrections() }
    /// Every key the player can choose, named by the analysis script.
    private(set) var keyNames: [KeyName] = []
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
    /// The loop that is playing, to save.
    private var loop: Audio?
    private var recordingStart = 0.0
    /// Audio has started at least once; breaks before that are ignored.
    private var prepared = false
    /// `prepare()` is running, so a second tap or the screen coming back does not start another.
    private var isPreparing = false
    /// Start-up stopped because the microphone is not allowed: the screen offers Settings.
    private(set) var microphoneDenied = false
    /// Audio is stopped for the background and waits for the screen to come back.
    private(set) var isSuspended = false
    /// An interruption ended without the system saying to resume (another app may be playing):
    /// audio stays stopped until a tap or the screen coming back.
    private(set) var isPaused = false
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
        if reading == nil {
            do {
                let analyzer = try LoopAnalyzer()
                keyNames = try await analyzer.keyNames()
                // Kept only once it answers, so a retry after a failure starts it afresh.
                reading = makeReading(analyzer)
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

    private func makeReading(_ analyzer: LoopAnalyzer) -> LoopReading {
        let reading = LoopReading(theory: analyzer)
        reading.onResult = { [weak self] result, corrections in self?.keep(result, corrections: corrections) }
        reading.onFailure = { [weak self] error in
            Log.analysis.error("Analysis failed: \(error, privacy: .public)")
            guard self?.phase == .looping else { return }
            self?.phase = .failed("The loop could not be analysed. Tap to try again.")
        }
        return reading
    }

    /// Write a new reading of the playing loop to its saved record, if it is saved.
    private func keep(_ result: LoopAnalysis, corrections: Corrections) {
        guard let savedLoop, let library else { return }
        savedLoop.update(from: result, corrections: corrections)
        do {
            try library.commit()
            Log.library.debug("Saved loop updated with \(result.beats?.count ?? 0) beats")
        } catch {
            notice = "Your latest changes to this loop could not be saved."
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
        if isPaused {
            resumeFromPause()
            return
        }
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
        reading?.clear()
        loop = nil
        savedLoop = nil
        notice = nil
        phase = .idle
    }

    private func closeLoop(at end: Double) {
        do {
            let loop = try engine.cutLoop(from: recordingStart, to: end)
            start(loop)
            reading?.read(loop)
        } catch {
            Log.audio.notice("No loop between the taps: \(error, privacy: .public)")
            phase = .failed("That loop was too short to hear. Tap to try again.")
        }
    }

    private func start(_ loop: Audio) {
        engine.play(loop)
        self.loop = loop
        loopLength = loop.duration
        phase = .looping
    }

    /// Read the loop as twice or half as many beats: the tempo doubles or halves.
    func scaleBeats(by factor: Double) { reading?.scaleBeats(by: factor) }

    /// Whether the loop can be read at `factor` times its beats (see `LoopAnalysis.beatCount`).
    func canScaleBeats(by factor: Double) -> Bool { reading?.canScaleBeats(by: factor) ?? false }

    /// Set the loop's key (nil goes back to the detected one) and read the loop again.
    func setKey(_ choice: Corrections.KeyChoice?) { reading?.setKey(choice) }

    /// Set the chord at `index` (nil for "no chord") and read the loop again.
    func setChord(_ index: Int, to chord: LoopAnalysis.Chord.Value?) { reading?.setChord(index, to: chord) }

    /// Go back to the detected chord at `index`.
    func resetChord(_ index: Int) { reading?.resetChord(index) }

    /// The chord the player can set with `root` and `quality`, named for the loop's key.
    func chordName(root: Int, quality: String) -> String? { reading?.chordName(root: root, quality: quality) }

    /// Read the loop as one of its other readings.
    func choose(_ candidate: LoopAnalysis.TempoCandidate) { reading?.choose(candidate) }

    /// Whether the loop is being read as `candidate` now.
    func isCurrent(_ candidate: LoopAnalysis.TempoCandidate) -> Bool { reading?.isCurrent(candidate) ?? false }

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
        savedLoop = saved
        start(audio)
        reading?.read(
            audio, as: saved.beats.map { LoopReading.Reading(beats: $0, beatsPerBar: saved.beatsPerBar) },
            corrections: saved.savedCorrections)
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

    /// An interruption is over. Audio comes back only when the system says to resume; otherwise
    /// another app may have the audio, and Loop waits to be asked.
    func interruptionEnded(shouldResume: Bool) {
        guard prepared else { return }
        if shouldResume {
            audioReturned()
            return
        }
        engine.suspend()
        isPaused = true
        Log.audio.notice("Interruption ended without resume: paused")
    }

    /// The player asked for the audio back after a pause: listen again and play the loop from its
    /// start. A recording the interruption broke is cleared, as its tap would.
    private func resumeFromPause() {
        isPaused = false
        audioReturned()
        if case .failed = phase { phase = .idle }
    }

    /// The audio may run again: listen anew and play the loop from its start. Waits for the
    /// screen when the app is in the background, and for the player when paused.
    func audioReturned() {
        guard prepared, !isSuspended, !isPaused else { return }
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
        isPaused = false
        if needsRebuild { rebuildEngine() } else { audioReturned() }
    }

    private func watchBreaks() {
        let center = NotificationCenter.default
        watchers.append(Task { [weak self] in
            // `Notification` is not Sendable: reduce it to a Bool inside the sequence.
            // `Notification` is not Sendable: reduce it to began, or ended with whether to resume.
            let interruptions = center.notifications(named: AVAudioSession.interruptionNotification)
                .compactMap { note -> (began: Bool, shouldResume: Bool)? in
                    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                        let type = AVAudioSession.InterruptionType(rawValue: raw)
                    else { return nil }
                    let options = AVAudioSession.InterruptionOptions(
                        rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                    return (type == .began, options.contains(.shouldResume))
                }
            for await event in interruptions {
                if event.began {
                    self?.audioBroke()
                } else {
                    self?.interruptionEnded(shouldResume: event.shouldResume)
                }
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
