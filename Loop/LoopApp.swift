import SwiftUI

@main
struct LoopApp: App {
    var body: some Scene {
        WindowGroup {
            RecorderView()
                .preferredColorScheme(.dark)
        }
    }
}
