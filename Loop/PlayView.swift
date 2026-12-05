import LoopCore
import SwiftUI

/// The play mode's screen: a loop made by playing pads.
struct PlayView: View {
    let model: PlayModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text(prompt)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .accessibilityIdentifier("play-prompt")
            if model.isPaused {
                Button("Resume", systemImage: "play.fill") { model.resumeFromPause() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("play-resume")
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color("Background").ignoresSafeArea())
        .task { model.prepare() }
    }

    private var prompt: String {
        if let failure = model.failure { return failure }
        if model.isPaused { return "Paused. Tap to resume" }
        return model.isRunning ? "Ready" : "Starting the audio"
    }
}
