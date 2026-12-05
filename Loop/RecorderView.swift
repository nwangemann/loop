import LoopCore
import SwiftUI

struct RecorderView: View {
    @State private var model = RecorderModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsLoops = false
    @State private var playhead = Playhead()

    var body: some View {
        // Fills the screen at ordinary text sizes, and scrolls when large text no longer fits.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 16)
                    // Nothing to animate under the Loops sheet, which covers the ring, or off screen.
                    LoopButton(model: model, playhead: playhead, paused: showsLoops || scenePhase != .active || model.isPaused)
                    Spacer(minLength: 16)
                    AnalysisPanel(model: model, playhead: playhead)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color("Background").ignoresSafeArea())
        .sheet(isPresented: $showsLoops) {
            if let library = model.library {
                LoopsList(model: model)
                    .modelContainer(library.container)
            }
        }
        .task { await model.prepare() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                model.audioBroke()
                model.suspend()
            case .active:
                model.unsuspend()
            default:
                break
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Loop")
                .font(.title2.weight(.semibold))
            Spacer()
            if model.usesDemoInput {
                Text("Demo input")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.12), in: Capsule())
                    .accessibilityIdentifier("demo-badge")
            }
            if model.library != nil {
                if model.phase == .looping, model.analysis != nil {
                    let saved = model.savedLoop != nil
                    Button(saved ? "Saved" : "Save", systemImage: saved ? "checkmark" : "square.and.arrow.down") {
                        model.save()
                    }
                    .lineLimit(1)
                    // Once saved, a tick is enough, and leaves room for Share.
                    .labelStyle(SavedLabelStyle(iconOnly: saved))
                    .disabled(saved)
                    .accessibilityIdentifier("save-loop")
                    if let library = model.library, let savedLoop = model.savedLoop {
                        ShareLink(items: library.shareFiles(for: savedLoop)) { file in
                            SharePreview(file.lastPathComponent)
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("share-loop")
                    }
                }
                Button("Loops", systemImage: "list.bullet") { showsLoops = true }
                    .labelStyle(.iconOnly)
                    .disabled(isRecording)
                    .accessibilityIdentifier("loops-button")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private var isRecording: Bool {
        if case .recording = model.phase { true } else { false }
    }
}

/// The chord under the playhead. The ring works it out every frame and sets it only when it
/// changes; only the views that read it redraw then (the chord row and the button's VoiceOver
/// value), not the panel around them, whose menus would be rebuilt while open.
@MainActor
@Observable
final class Playhead {
    var sounding: Int?
}

/// The one control: tap to start a loop, tap to close it, tap to clear it.
private struct LoopButton: View {
    let model: RecorderModel
    /// The ring keeps it up to date while a loop plays.
    let playhead: Playhead
    /// Stop redrawing the ring: it is covered or off screen.
    let paused: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            Button(action: model.tap) {
                ZStack {
                    // Only the ring redraws every frame, and only while a loop plays and is in
                    // view. 60 frames a second is smooth for a ring that turns once a loop; ProMotion
                    // screens would otherwise draw it at 120. The button itself is rebuilt only when
                    // the sounding chord changes.
                    Group {
                        if model.phase == .looping {
                            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { _ in
                                let position = model.position()
                                let chords = model.analysis?.chords ?? []
                                LoopRing(chords: chords, length: model.loopLength, position: position)
                                    .onChange(of: RingLayout.sounding(chords: chords, at: position), initial: true) {
                                        _, index in playhead.sounding = index
                                    }
                            }
                        } else {
                            LoopRing(chords: [], length: 0, position: nil)
                        }
                    }
                    .accessibilityIdentifier("loop-ring")
                    glyph
                }
                .frame(width: LoopRing.size, height: LoopRing.size)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact, trigger: model.phase)
            .accessibilityIdentifier("loop-button")
            .accessibilityLabel(label)
            .accessibilityValue(soundingName)

            Text(prompt)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .accessibilityIdentifier("prompt")

            if model.microphoneDenied, case .failed = model.phase,
                let settings = URL(string: UIApplication.openSettingsURLString)
            {
                Button("Open Settings") { openURL(settings) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("open-settings")
            }
        }
    }

    @ViewBuilder private var glyph: some View {
        if model.isPaused {
            Image(systemName: "play.fill")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Color.accentColor)
        } else {
            phaseGlyph
        }
    }

    @ViewBuilder private var phaseGlyph: some View {
        switch model.phase {
        case .idle, .failed:
            Circle().fill(Color.accentColor).frame(width: 120, height: 120)
        case .recording(let since):
            VStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10).fill(Color.accentColor).frame(width: 64, height: 64)
                Text(since, style: .timer)
                    .font(.title3.monospacedDigit())
            }
        case .looping:
            Image(systemName: "xmark")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.primary)
        }
    }

    /// Name of the chord under the playhead, for VoiceOver and the UI tests.
    private var soundingName: String {
        guard model.phase == .looping, let sounding = playhead.sounding, let chords = model.analysis?.chords,
            chords.indices.contains(sounding)
        else { return "" }
        return chords[sounding].name
    }

    private var label: String {
        if model.isPaused { return "Resume" }
        return switch model.phase {
        case .idle, .failed: "Start loop"
        case .recording: "Close loop"
        case .looping: "Clear loop"
        }
    }

    private var prompt: String {
        if model.isPaused { return "Paused. Tap to resume" }
        if let notice = model.notice { return notice }
        return switch model.phase {
        case .idle: "Tap on the first beat to start a loop"
        case .recording: "Tap on the first beat again to close it"
        case .looping: "Looping. Tap to clear"
        case .failed(let message): message
        }
    }
}

/// Title and icon, or only the icon (the title stays the accessibility label).
private struct SavedLabelStyle: LabelStyle {
    let iconOnly: Bool

    /// The system styles are applied to the label, not called: their `makeBody` reads the
    /// environment, which only works once the style is installed on a view.
    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            Label(configuration).labelStyle(.iconOnly)
        } else {
            Label(configuration).labelStyle(.titleAndIcon)
        }
    }
}
