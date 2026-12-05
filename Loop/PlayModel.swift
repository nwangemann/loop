import Foundation
import LoopCore
import Observation

/// What the play screen shows and does: a loop made by playing pads. It owns the pattern, the
/// renderer that plays it and the audio engine behind that.
@MainActor
@Observable
final class PlayModel: AudioBreaksDelegate {
    /// The loop as the player sees it; the renderer holds its own copy.
    private(set) var pattern = PlayPattern()
    /// The audio is rendering.
    private(set) var isRunning = false
    /// The audio could not start; said on screen.
    private(set) var failure: String?
    /// An interruption ended without the system saying to resume: another app may be playing,
    /// so the audio stays stopped until the player asks.
    private(set) var isPaused = false

    @ObservationIgnored private let renderer: PlayRenderer
    @ObservationIgnored private let audio: PlayAudio
    @ObservationIgnored private let breaks = AudioBreaks()
    @ObservationIgnored private var prepared = false
    /// Another mode or another app has the screen.
    @ObservationIgnored private var isSuspended = false
    /// A media services reset came while suspended: the engine is rebuilt on return.
    @ObservationIgnored private var needsRebuild = false

    init(mutesPlayback: Bool = UserDefaults.standard.bool(forKey: "mutePlayback")) {
        let renderer = PlayRenderer(pattern: PlayPattern())
        self.renderer = renderer
        audio = PlayAudio(renderer: renderer, mutesPlayback: mutesPlayback)
    }

    /// Start the audio when the screen first appears. After a failure, tries again.
    func prepare() {
        guard !prepared else { return }
        do {
            try audio.start()
        } catch {
            Log.audio.error("Play audio did not start: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
            return
        }
        failure = nil
        prepared = true
        isRunning = audio.isRunning
        breaks.start(delegate: self)
        breaks.watchRoutes(audio.routeChanges())
    }

    /// Another mode or the background took the screen: stop the audio.
    func suspend() {
        guard prepared else { return }
        renderer.send(.allNotesOff)
        audio.suspend()
        isSuspended = true
        isRunning = false
    }

    /// The screen is back after `suspend()`.
    func unsuspend() {
        guard prepared else { return prepare() }
        guard isSuspended else { return }
        isSuspended = false
        isPaused = false
        if needsRebuild { rebuild() } else { audioReturned() }
    }

    /// The player asked for the audio back after a pause.
    func resumeFromPause() {
        isPaused = false
        audioReturned()
    }

    // MARK: Breaks

    /// Nothing is lost when the audio breaks: the pattern and the place in it are the
    /// renderer's, not the engine's.
    func audioBroke() {
        guard prepared else { return }
        isRunning = audio.isRunning
    }

    func interruptionEnded(shouldResume: Bool) {
        guard prepared else { return }
        if shouldResume {
            audioReturned()
            return
        }
        audio.suspend()
        isRunning = false
        isPaused = true
        Log.audio.notice("Interruption ended without resume: play paused")
    }

    func audioReturned() {
        guard prepared, !isSuspended, !isPaused else { return }
        do {
            try audio.resume()
            failure = nil
        } catch {
            Log.audio.error("Play audio did not restart: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
        }
        isRunning = audio.isRunning
    }

    func audioReset() {
        guard prepared else { return }
        guard !isSuspended else {
            needsRebuild = true
            return
        }
        rebuild()
    }

    private func rebuild() {
        needsRebuild = false
        do {
            try audio.rebuild()
            failure = nil
            Log.audio.notice("Play audio rebuilt after a media services reset")
        } catch {
            Log.audio.error("Play audio did not rebuild: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
        }
        isRunning = audio.isRunning
        breaks.watchRoutes(audio.routeChanges())
    }
}
