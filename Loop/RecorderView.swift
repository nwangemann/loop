import LoopCore
import SwiftUI

struct RecorderView: View {
    @State private var model = RecorderModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsLoops = false

    var body: some View {
        // Fills the screen at ordinary text sizes, and scrolls when large text no longer fits.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 16)
                    LoopButton(model: model)
                    Spacer(minLength: 16)
                    AnalysisPanel(model: model)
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

/// The one control: tap to start a loop, tap to close it, tap to clear it.
private struct LoopButton: View {
    let model: RecorderModel
    /// Name of the chord under the playhead, for VoiceOver and the UI tests.
    @State private var soundingChord = ""

    var body: some View {
        VStack(spacing: 20) {
            Button(action: model.tap) {
                ZStack {
                    // Only the ring redraws every frame, and only while a loop plays. The button
                    // itself is rebuilt only when the sounding chord changes.
                    Group {
                        if model.phase == .looping {
                            TimelineView(.animation) { _ in
                                let position = model.position()
                                let chords = model.analysis?.chords ?? []
                                let sounding = RingLayout.sounding(chords: chords, at: position)
                                LoopRing(chords: chords, length: model.loopLength, position: position)
                                    .onChange(of: sounding.map { chords[$0].name } ?? "", initial: true) { _, name in
                                        soundingChord = name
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
            .accessibilityValue(model.phase == .looping ? soundingChord : "")

            Text(prompt)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .accessibilityIdentifier("prompt")
        }
    }

    @ViewBuilder private var glyph: some View {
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

    private var label: String {
        switch model.phase {
        case .idle, .failed: "Start loop"
        case .recording: "Close loop"
        case .looping: "Clear loop"
        }
    }

    private var prompt: String {
        switch model.phase {
        case .idle: "Tap on the first beat to start a loop"
        case .recording: "Tap on the first beat again to close it"
        case .looping: "Looping. Tap to clear"
        case .failed(let message): message
        }
    }
}

/// Key, tempo and chords of the loop, with the chord sounding now picked out.
private struct AnalysisPanel: View {
    let model: RecorderModel
    /// Whether the key's details are shown under the summary.
    @State private var showsKey = false
    /// Index of the chord whose sheet is open.
    @State private var shown: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let analysis = model.analysis {
                summary(analysis)
                chords(analysis)
                controls(analysis)
            } else if model.phase == .looping {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Listening to the loop…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityIdentifier("analysing")
            } else {
                Text("Chords, key and tempo appear here once a loop is playing.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        .sheet(isPresented: Binding(get: { shown != nil }, set: { if !$0 { shown = nil } })) {
            if let analysis = model.analysis, let shown, shown < (analysis.chords?.count ?? 0) {
                ChordSheet(model: model, analysis: analysis, index: shown)
                    .presentationDetents([.medium, .large])
            }
        }
        .onChange(of: model.analysis) { old, new in
            // A correction reruns the analysis with the sheet open: keep it open unless the chords
            // it points at are gone.
            if new?.chords?.count != old?.chords?.count { shown = nil }
            showsKey = false
        }
    }

    private func summary(_ analysis: LoopAnalysis) -> some View {
        let key = analysis.keys?.first
        let rival = key?.rival.flatMap { $0.note ?? $0.name }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Key").font(.caption).foregroundStyle(.secondary)
                    keyName(key?.name ?? "—", isAGuess: analysis.keyIsAGuess, opens: key != nil)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Tempo").font(.caption).foregroundStyle(.secondary)
                    tempo(analysis)
                }
            }
            if analysis.keySetByPlayer {
                Text("Set by you")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("key-note")
            } else if let caveat = analysis.keyCaveat {
                Text(caveat)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("key-note")
            }
            if let suggestion = analysis.keySuggestion {
                HStack {
                    Text("Your chords fit \(suggestion.name) better")
                        .font(.footnote)
                    Spacer()
                    Button("Use it") { model.setKey(suggestion.choice) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.isAnalysing)
                        .accessibilityIdentifier("key-suggestion")
                }
            }
            if showsKey {
                keyDisclosure(analysis, rival: rival)
            }
        }
    }

    /// Under the key, on a tap: the key that fits almost as well, what soundscape says about the
    /// key, and the ways to change it.
    private func keyDisclosure(_ analysis: LoopAnalysis, rival: String?) -> some View {
        let key = analysis.keys?.first
        return VStack(alignment: .leading, spacing: 8) {
            if let rival {
                Text("Could also be \(rival)")
                    .font(.footnote)
                    .accessibilityIdentifier("key-rival")
            }
            if let text = analysis.keyExplanation?.text {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("key-text")
            }
            HStack {
                if let other = key?.rival, let name = other.name {
                    Button("Use \(name)") { model.setKey(.init(tonic: other.tonic, mode: other.mode)) }
                        .accessibilityIdentifier("key-use-rival")
                }
                if !model.keyNames.isEmpty {
                    Menu("Other key…") {
                        ForEach(["major", "minor"], id: \.self) { mode in
                            Section(mode.capitalized) {
                                ForEach(model.keyNames.filter { $0.mode == mode }) { name in
                                    Button(name.name) { model.setKey(name.choice) }
                                }
                            }
                        }
                    }
                    .accessibilityIdentifier("key-menu")
                }
                if analysis.keySetByPlayer {
                    Button("Use detected key") { model.setKey(nil) }
                        .accessibilityIdentifier("key-reset")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.isAnalysing)
        }
    }

    /// The tempo. When the loop has other readings, a menu of them, the current one ticked.
    @ViewBuilder private func tempo(_ analysis: LoopAnalysis) -> some View {
        let text = Text(analysis.tempo.map { "\(Int($0.rounded())) BPM" } ?? "—")
            .font(.title3.weight(.semibold).monospacedDigit())
            .accessibilityIdentifier("tempo")
        if model.readings.count >= 2 {
            Menu {
                ForEach(model.readings.prefix(4), id: \.label) { reading in
                    Button { model.choose(reading) } label: {
                        if model.isCurrent(reading) {
                            Label(reading.label, systemImage: "checkmark")
                        } else {
                            Text(reading.label)
                        }
                    }
                }
            } label: {
                text
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .disabled(model.isAnalysing)
            .accessibilityIdentifier("tempo-menu")
        } else {
            text
        }
    }

    /// The key's name. A tap shows the key that fits almost as well and the ways to change it.
    @ViewBuilder private func keyName(_ name: String, isAGuess: Bool, opens: Bool) -> some View {
        let text = Text(name)
            .font(.title3.weight(.semibold))
            .foregroundStyle(isAGuess ? Color.secondary : Color.primary)
        if opens {
            Button { showsKey.toggle() } label: { text }
                .buttonStyle(.plain)
                .accessibilityIdentifier("key")
                .accessibilityHint(showsKey ? "Hides the key's details" : "Shows other keys that fit, and lets you set the key")
        } else {
            text.accessibilityIdentifier("key")
        }
    }

    private func chords(_ analysis: LoopAnalysis) -> some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { _ in
            let position = model.position()
            HStack(spacing: 6) {
                ForEach(Array((analysis.chords ?? []).enumerated()), id: \.element.id) { index, chord in
                    let sounding = position >= chord.start && position < chord.end
                    let numeral = analysis.numeral(at: chord.start)
                    let explained = analysis.explanation(forChord: index) != nil
                    Button { shown = index } label: {
                        VStack(spacing: 4) {
                            Text(chord.name)
                                .font(.headline)
                                // A chord the player set is underlined.
                                .underline(chord.userSet == true)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text(numeral ?? " ")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(
                            sounding ? Color.accentColor.opacity(0.9) : Color.primary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 10))
                        // A chord from outside the key has a card: a dot invites the tap.
                        .overlay(alignment: .topTrailing) {
                            if explained {
                                Circle().fill(sounding ? Color.white : Color.accentColor).frame(width: 7, height: 7).padding(6)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(chord.name), \(numeral ?? "")")
                    .accessibilityHint(explained ? "Explains this chord, from outside the key" : "Explains this chord")
                    .accessibilityIdentifier("chord-\(index)")
                }
            }
        }
        // Four chips share a row, so their names stop growing where they would no longer fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chords")
    }

    private func controls(_ analysis: LoopAnalysis) -> some View {
        // One row at ordinary text sizes; at large sizes the buttons and the timing stack rather
        // than break their words.
        ViewThatFits(in: .horizontal) {
            HStack {
                scaleButtons
                Spacer()
                analysisTime
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack { scaleButtons }
                analysisTime
            }
            VStack(alignment: .leading, spacing: 8) {
                scaleButtons
                analysisTime
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(model.isAnalysing)
    }

    @ViewBuilder private var scaleButtons: some View {
        Button("Half time") { model.scaleBeats(by: 0.5) }
            .lineLimit(1)
            .accessibilityIdentifier("half-time")
        Button("Double time") { model.scaleBeats(by: 2) }
            .lineLimit(1)
            .accessibilityIdentifier("double-time")
    }

    @ViewBuilder private var analysisTime: some View {
        if let milliseconds = model.analysisMilliseconds {
            Text("Analysed in \(milliseconds) ms")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .accessibilityIdentifier("analysis-time")
        }
    }
}

/// Title and icon, or only the icon (the title stays the accessibility label).
private struct SavedLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            IconOnlyLabelStyle().makeBody(configuration: configuration)
        } else {
            TitleAndIconLabelStyle().makeBody(configuration: configuration)
        }
    }
}
