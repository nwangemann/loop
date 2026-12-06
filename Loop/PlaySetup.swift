import LoopCore
import SwiftUI

/// The loop's settings in a row: tempo (with swing behind it), length, meter, a menu for
/// keeping the pattern and for its effects, and the metronome.
/// All can change while the loop plays.
struct PlaySetup: View {
    let model: PlayModel
    var readInAnalyze: () -> Void = {}
    @State private var showsTempo = false
    /// The meter chosen while the loop has hits, waiting for the player to agree to lose them.
    @State private var pendingMeter: Meter?
    @State private var showsPatterns = false
    @State private var showsEffects = false
    @State private var showsBacking = false

    var body: some View {
        let pattern = model.pattern
        HStack(spacing: 8) {
            // A backing loop sets the tempo, the length and the meter: the three stand still.
            Button("\(Int(pattern.tempo.rounded())) BPM") { showsTempo = true }
                .disabled(model.isBacked)
                .accessibilityIdentifier("tempo")
                .popover(isPresented: $showsTempo) {
                    TempoPanel(model: model)
                        .presentationCompactAdaptation(.popover)
                }

            Menu {
                ForEach(pattern.barChoices, id: \.self) { bars in
                    Button(Self.barsName(bars)) { model.setBars(bars) }
                }
            } label: {
                Text(Self.barsName(pattern.bars))
            }
            .disabled(model.isBacked)
            .accessibilityIdentifier("bars")

            Menu {
                ForEach(Meter.named, id: \.name) { choice in
                    Button(choice.name) {
                        if pattern.isEmpty { model.setMeter(choice.meter) } else if choice.meter != pattern.meter { pendingMeter = choice.meter }
                    }
                }
            } label: {
                Text(pattern.meter.name)
            }
            .disabled(model.isBacked)
            .accessibilityIdentifier("meter")

            Spacer(minLength: 0)

            // One menu, not three buttons: the row has to fit a small phone.
            Menu {
                if model.library != nil {
                    Button(model.isSaved ? "Saved" : "Save", systemImage: "square.and.arrow.down") { model.save() }
                        .disabled(model.isSaved || (model.pattern.isEmpty && model.savedPattern == nil))
                    Button("Patterns", systemImage: "list.bullet") { showsPatterns = true }
                    Button(model.isBacked ? "Backing loop: on" : "Backing loop", systemImage: "waveform.badge.plus") {
                        showsBacking = true
                    }
                }
                Button("Read it in Analyze", systemImage: "waveform") { readInAnalyze() }
                    .disabled(model.pattern.sceneIsEmpty)
                Button("Effects", systemImage: "dot.radiowaves.left.and.right") { showsEffects = true }
            } label: {
                Label("Pattern", systemImage: model.isSaved ? "checkmark.circle" : "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .accessibilityIdentifier("pattern-menu")
            .accessibilityValue(model.isSaved ? "Saved" : "Not saved")
            .popover(isPresented: $showsEffects) {
                EffectsPanel(model: model)
                    .presentationCompactAdaptation(.popover)
            }

            Button("Metronome", systemImage: "metronome") { model.toggleMetronome() }
                .labelStyle(.iconOnly)
                .tint(model.metronomeOn ? .accentColor : .secondary)
                .accessibilityIdentifier("metronome")
                .accessibilityValue(model.metronomeOn ? "On" : "Off")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .lineLimit(1)
        .sheet(isPresented: $showsPatterns) {
            if let library = model.library {
                PatternsList(model: model)
                    .modelContainer(library.container)
            }
        }
        .sheet(isPresented: $showsBacking) {
            if let library = model.library {
                BackingPicker(model: model)
                    .modelContainer(library.container)
            }
        }
        .confirmationDialog(
            "Changing the meter clears the loop", isPresented: Binding(get: { pendingMeter != nil }, set: { if !$0 { pendingMeter = nil } }),
            titleVisibility: .visible
        ) {
            Button("Clear and change", role: .destructive) {
                if let pendingMeter { model.setMeter(pendingMeter) }
                pendingMeter = nil
            }
            .accessibilityIdentifier("meter-confirm")
            Button("Cancel", role: .cancel) { pendingMeter = nil }
        }
    }

    private static func barsName(_ bars: Int) -> String {
        bars == 1 ? "1 bar" : "\(bars) bars"
    }
}

/// The effects the whole pattern shares: the echo's time and tail (each layer has its own
/// amount, in its settings) and the reverb.
private struct EffectsPanel: View {
    let model: PlayModel

    var body: some View {
        let effects = model.pattern.fx
        VStack(alignment: .leading, spacing: 14) {
            Text("Echo every")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker(
                "Echo every",
                selection: Binding(get: { effects.echoSteps }, set: { steps in model.setEffects("time") { $0.echoSteps = steps } })
            ) {
                ForEach(PlayEffects.echoStepChoices, id: \.self) { Text("\($0) steps").tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("echo-time")

            Text("Echo tail")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { Double(effects.echoFeedback) },
                    set: { tail in model.setEffects("tail") { $0.echoFeedback = Float(tail) } }),
                in: Double(PlayEffects.feedbackRange.lowerBound)...Double(PlayEffects.feedbackRange.upperBound)
            )
            .accessibilityLabel("Echo tail")
            .accessibilityIdentifier("echo-tail")

            Text("Reverb")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { Double(effects.reverb) }, set: { room in model.setEffects("reverb") { $0.reverb = Float(room) } }),
                in: 0...1
            )
            .accessibilityLabel("Reverb")
            .accessibilityIdentifier("reverb")

            Text("Each layer's own echo is in its settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 280)
    }
}

/// Tempo by slider or a beat at a time, and swing.
private struct TempoPanel: View {
    let model: PlayModel

    var body: some View {
        let pattern = model.pattern
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Slower", systemImage: "minus") { model.setTempo(pattern.tempo - 1) }
                    .accessibilityIdentifier("tempo-down")
                Text("\(Int(pattern.tempo.rounded())) BPM")
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("tempo-readout")
                Button("Faster", systemImage: "plus") { model.setTempo(pattern.tempo + 1) }
                    .accessibilityIdentifier("tempo-up")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            // Holding a button runs the tempo along.
            .buttonRepeatBehavior(.enabled)

            Slider(
                value: Binding(get: { pattern.tempo }, set: { model.setTempo($0) }),
                in: PlayPattern.tempoRange, step: 1
            )
            .accessibilityLabel("Tempo")
            .accessibilityIdentifier("tempo-slider")

            Text("Swing")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { pattern.swing }, set: { model.setSwing($0) }),
                in: PlayPattern.swingRange
            )
            .disabled(!pattern.meter.stepsPerBeat.isMultiple(of: 2))
            .accessibilityLabel("Swing")
            .accessibilityIdentifier("swing-slider")
        }
        .padding(16)
        .frame(width: 280)
    }
}
