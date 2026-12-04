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

    static func install() {
        var token: Int32 = 0
        notify_register_dispatch(resetMediaServices, &token, .main) { _ in
            NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        }
    }
}
#endif
