#if DEBUG
import AVFAudio
import notify

/// Hooks that let a test produce events the simulator cannot. Debug builds only.
enum DebugHooks {
    /// Darwin notification name: post it (from a UI test, or with
    /// `xcrun simctl spawn <device> notifyutil -p app.loop.Loop.resetMediaServices`) and the app
    /// receives `AVAudioSession.mediaServicesWereResetNotification`, as after the system's audio
    /// server restarts. The real audio objects survive, so this exercises the app's rebuild,
    /// not their loss.
    static let resetMediaServices = "app.loop.Loop.resetMediaServices"
    /// Darwin notification names for an interruption: it begins, then ends with or without the
    /// system's `.shouldResume`. The app receives `AVAudioSession.interruptionNotification` with
    /// that type and option; the session itself is not interrupted.
    static let interruptionBegan = "app.loop.Loop.interruptionBegan"
    static let interruptionEnded = "app.loop.Loop.interruptionEnded"
    static let interruptionEndedResume = "app.loop.Loop.interruptionEndedResume"

    static func install() {
        var token: Int32 = 0
        notify_register_dispatch(resetMediaServices, &token, .main) { _ in
            NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        }
        on(interruptionBegan) { postInterruption(.began) }
        on(interruptionEnded) { postInterruption(.ended) }
        on(interruptionEndedResume) { postInterruption(.ended, options: .shouldResume) }
    }

    private static func on(_ name: String, _ action: @escaping @Sendable () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch(name, &token, .main) { _ in action() }
    }

    private static func postInterruption(
        _ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions = []
    ) {
        var info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if type == .ended { info[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: info)
    }
}
#endif
