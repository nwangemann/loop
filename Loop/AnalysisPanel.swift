import LoopCore
import SwiftUI

/// Key, tempo and chords of the loop, with the chord sounding now picked out.
struct AnalysisPanel: View {
    let model: RecorderModel
    /// The chord under the playhead; only the chord row reads it.
    let playhead: Playhead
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
        ChordRow(analysis: analysis, playhead: playhead) { shown = $0 }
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
            .disabled(!model.canScaleBeats(by: 0.5))
            .accessibilityIdentifier("half-time")
        Button("Double time") { model.scaleBeats(by: 2) }
            .lineLimit(1)
            .disabled(!model.canScaleBeats(by: 2))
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

/// The loop's chords as a row of chips, the sounding one filled. A tap opens the chord's sheet.
/// Its own view, so that only it redraws when the sounding chord changes.
private struct ChordRow: View {
    let analysis: LoopAnalysis
    let playhead: Playhead
    let open: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array((analysis.chords ?? []).enumerated()), id: \.element.id) { index, chord in
                let isSounding = index == playhead.sounding
                let numeral = analysis.numeral(at: chord.start)
                let explained = analysis.explanation(forChord: index) != nil
                Button { open(index) } label: {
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
                        isSounding ? Color.accentColor.opacity(0.9) : Color.primary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10))
                    // A chord from outside the key has a card: a dot invites the tap.
                    .overlay(alignment: .topTrailing) {
                        if explained {
                            Circle().fill(isSounding ? Color.white : Color.accentColor).frame(width: 7, height: 7).padding(6)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(chord.name), \(numeral ?? "")")
                .accessibilityHint(
                    explained
                        ? "Explains this chord from outside the key, and lets you change it"
                        : "Shows this chord's numeral, and lets you change it")
                .accessibilityIdentifier("chord-\(index)")
            }
        }
        // Four chips share a row, so their names stop growing where they would no longer fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chords")
    }
}
