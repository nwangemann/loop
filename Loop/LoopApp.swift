import SwiftUI

@main
struct LoopApp: App {
    init() {
        #if DEBUG
        DebugHooks.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RecorderView()
        }
    }
}
