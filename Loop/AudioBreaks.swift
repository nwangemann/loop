import AVFAudio

/// What a mode's model does when the audio breaks and comes back. Both modes hear the same
/// events; each decides what they mean for it.
@MainActor
protocol AudioBreaksDelegate: AnyObject {
    /// The audio stopped: an interruption began, the route changed, or the media services
    /// were lost.
    func audioBroke()
    /// An interruption is over. Without `shouldResume` another app may have the audio.
    func interruptionEnded(shouldResume: Bool)
    /// The audio may run again after a route change.
    func audioReturned()
    /// The media services were reset: every audio object is dead and must be built again.
    func audioReset()
}

/// Turns the system's audio notifications into calls on a delegate: interruptions (a call,
/// another app's audio), the media services being lost or reset, and an engine's route changes
/// (headphones in or out, another device).
@MainActor
final class AudioBreaks {
    private weak var delegate: (any AudioBreaksDelegate)?
    private var watchers: [Task<Void, Never>] = []
    /// Watches one engine's route changes; replaced with the engine.
    private var routeWatcher: Task<Void, Never>?

    /// Start watching the session. Call once, when the audio first comes up.
    func start(delegate: any AudioBreaksDelegate) {
        guard watchers.isEmpty else { return }
        self.delegate = delegate
        let center = NotificationCenter.default
        watchers.append(Task { [weak self] in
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
                    self?.delegate?.audioBroke()
                } else {
                    self?.delegate?.interruptionEnded(shouldResume: event.shouldResume)
                }
            }
        })
        watchers.append(Task { [weak self] in
            for await _ in center.notifications(named: AVAudioSession.mediaServicesWereLostNotification).map({ _ in () }) {
                self?.delegate?.audioBroke()
            }
        })
        watchers.append(Task { [weak self] in
            for await _ in center.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in () }) {
                self?.delegate?.audioReset()
            }
        })
    }

    /// Watch an engine's route changes (`AVAudioEngineConfigurationChange`, by which time the
    /// engine has stopped), in place of the engine watched before. Call again with the new
    /// engine after a rebuild.
    func watchRoutes(_ changes: some AsyncSequence<Void, Never>) {
        routeWatcher?.cancel()
        routeWatcher = Task { [weak self] in
            for await _ in changes {
                self?.delegate?.audioBroke()
                self?.delegate?.audioReturned()
            }
        }
    }

    /// The route changes of `engine`, for `watchRoutes`.
    static func routeChanges(of engine: AVAudioEngine) -> some AsyncSequence<Void, Never> {
        NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange, object: engine)
            .map { _ in () }
    }
}
