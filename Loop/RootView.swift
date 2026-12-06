import LoopCore
import SwiftUI

/// The app's two modes, each a way into the theory of a loop. Analyze records what is played
/// into the microphone and names its chords, key and tempo; Create builds a loop from drum and
/// synth pads.
enum AppMode: String, CaseIterable, Identifiable {
    case analyze, create

    var id: Self { self }

    var title: String {
        switch self {
        case .analyze: "Analyze"
        case .create: "Create"
        }
    }

    /// The mode last used, or the one a launch argument names (`-mode create`). The names the
    /// modes had before (`listen`, `play`) are still read, so a remembered mode is kept.
    static var stored: AppMode {
        switch UserDefaults.standard.string(forKey: "mode") {
        case "create", "play": .create
        default: .analyze
        }
    }
}

/// The mode switch above the screen of the chosen mode. Both models live here, so each mode
/// keeps what it holds while the other is on screen, but only the one on screen runs audio:
/// the other is suspended exactly as the background suspends it.
struct RootView: View {
    @State private var mode = AppMode.stored
    @State private var recorder: RecorderModel
    @State private var play: PlayModel
    @Environment(\.scenePhase) private var scenePhase
    /// A pattern is being turned into audio for Analyze.
    @State private var isBouncing = false

    /// Both modes keep what they save in one library.
    init() {
        let library = LoopLibrary.open()
        _recorder = State(initialValue: RecorderModel(library: library))
        _play = State(initialValue: PlayModel(library: library))
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: $mode) {
                ForEach(AppMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .accessibilityIdentifier("mode-picker")

            switch mode {
            case .analyze: RecorderView(model: recorder)
            case .create: PlayView(model: play, readInAnalyze: readInAnalyze)
            }
        }
        .background(Color("Background").ignoresSafeArea())
        .onChange(of: mode) { old, new in
            // Stop the old mode's audio before the new one takes the session.
            suspend(old)
            resume(new)
            UserDefaults.standard.set(new.rawValue, forKey: "mode")
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: suspend(mode)
            case .active: resume(mode)
            default: break
            }
        }
    }

    /// Turn Create's pattern into audio and give it to Analyze as a loop, read at the tempo and
    /// meter it was made in. The bounce is worked out off the main thread.
    private func readInAnalyze() {
        guard !isBouncing, !play.pattern.sceneIsEmpty else { return }
        isBouncing = true
        let pattern = play.pattern
        // With a loop under the pattern, Analyze reads the two together, as they are heard.
        let backing = play.backingSamples
        Task {
            let audio = await Task.detached { PlayBounce.render(pattern, backing: backing) }.value
            isBouncing = false
            recorder.open(
                audio: audio, beats: pattern.bars * pattern.meter.beatsPerBar, beatsPerBar: pattern.meter.beatsPerBar)
            mode = .analyze
        }
    }

    private func suspend(_ mode: AppMode) {
        switch mode {
        case .analyze:
            recorder.audioBroke()
            recorder.suspend()
        case .create:
            play.suspend()
        }
    }

    /// A mode that has never been shown has nothing to resume: its screen starts it.
    private func resume(_ mode: AppMode) {
        switch mode {
        case .analyze: recorder.unsuspend()
        case .create: play.unsuspend()
        }
    }
}
