import LoopCore
import SwiftUI

struct RecorderView: View {
    @State private var model = RecorderModel()

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 16)
            LoopButton(model: model)
            Spacer(minLength: 16)
            AnalysisPanel(model: model)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
        .task { await model.prepare() }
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
                    .background(.white.opacity(0.12), in: Capsule())
                    .accessibilityIdentifier("demo-badge")
            }
        }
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
                .foregroundStyle(.white.opacity(0.85))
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
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private func summary(_ analysis: LoopAnalysis) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Key").font(.caption).foregroundStyle(.secondary)
                Text(analysis.keys?.first?.name ?? "—")
                    .font(.title3.weight(.semibold))
                    .accessibilityIdentifier("key")
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Tempo").font(.caption).foregroundStyle(.secondary)
                Text(analysis.tempo.map { "\(Int($0.rounded())) BPM" } ?? "—")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .accessibilityIdentifier("tempo")
            }
        }
    }

    private func chords(_ analysis: LoopAnalysis) -> some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { _ in
            let position = model.position()
            HStack(spacing: 6) {
                ForEach(Array((analysis.chords ?? []).enumerated()), id: \.element.id) { index, chord in
                    let sounding = position >= chord.start && position < chord.end
                    let numeral = analysis.numeral(at: chord.start)
                    VStack(spacing: 4) {
                        Text(chord.name)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(numeral ?? " ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(
                        sounding ? Color.accentColor.opacity(0.9) : .white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(chord.name), \(numeral ?? "")")
                    .accessibilityIdentifier("chord-\(index)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chords")
    }

    private func controls(_ analysis: LoopAnalysis) -> some View {
        HStack {
            Button("Half time") { model.scaleBeats(by: 0.5) }
                .accessibilityIdentifier("half-time")
            Button("Double time") { model.scaleBeats(by: 2) }
                .accessibilityIdentifier("double-time")
            Spacer()
            if let milliseconds = model.analysisMilliseconds {
                Text("Analysed in \(milliseconds) ms")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityIdentifier("analysis-time")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(model.isAnalysing)
    }
}
