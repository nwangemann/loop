import LoopCore
import SwiftUI

/// The loop's layers in a row. A tap gives a layer the pads; a tap on the layer that has them,
/// or a long press on any, opens its settings. The last button adds a layer.
struct LayerStrip: View {
    let model: PlayModel
    /// The layer whose settings are open.
    @State private var settings: Int?
    /// The step editor is open, on the layer that has the pads.
    @State private var editingSteps = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(model.pattern.tracks.indices, id: \.self) { index in
                chip(index)
            }
            if model.pattern.nextTrack != nil {
                Button("Add a layer", systemImage: "plus") { model.addLayer() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .disabled(!model.canAddLayer)
                    .accessibilityIdentifier("layer-add")
            }
            Spacer(minLength: 0)
        }
        .controlSize(.small)
        .lineLimit(1)
        .sheet(isPresented: $editingSteps) { StepEditor(model: model) }
    }

    private func chip(_ index: Int) -> some View {
        let track = model.pattern.tracks[index]
        let isSelected = index == model.selectedTrack
        let tint = model.pattern.layerTints[index].color
        return Button {
            if isSelected { settings = index } else { model.selectLayer(index) }
        } label: {
            HStack(spacing: 5) {
                // The layer's colour is on its chip whether or not it has the pads.
                Circle().fill(tint).frame(width: 8, height: 8)
                if track.muted { Image(systemName: "speaker.slash.fill").imageScale(.small) }
                Text(model.pattern.trackName(index))
            }
            .opacity(track.muted ? 0.6 : 1)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? tint : .secondary)
        .simultaneousGesture(
            LongPressGesture().onEnded { _ in
                model.selectLayer(index)
                settings = index
            }
        )
        .popover(isPresented: Binding(get: { settings == index }, set: { if !$0 { settings = nil } })) {
            LayerSettings(
                model: model, layer: index,
                editSteps: {
                    settings = nil
                    editingSteps = true
                },
                showMotion: {
                    settings = nil
                    model.showMotion(true)
                }
            )
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityIdentifier("layer-\(index)")
        .accessibilityLabel(model.pattern.trackName(index))
        .accessibilityValue(Self.value(track, isSelected: isSelected))
        .accessibilityHint(isSelected ? "Opens the layer's settings" : "Gives this layer the pads")
    }

    /// "Selected, 3 hits, muted".
    private static func value(_ track: PlayPattern.Track, isSelected: Bool) -> String {
        let hits = track.hitCount
        var parts = [hits == 0 ? "no hits" : hits == 1 ? "1 hit" : "\(hits) hits"]
        if isSelected { parts.insert("selected", at: 0) }
        if track.muted { parts.append("muted") }
        return parts.joined(separator: ", ")
    }
}

/// One layer's mute, volume, how much of it goes to the echo and, for a synth, its sound, and the ways into its step editor
/// and its motion surface.
private struct LayerSettings: View {
    let model: PlayModel
    let layer: Int
    /// Open the step editor in place of these settings.
    let editSteps: () -> Void
    /// Put the motion surface in the pads' place.
    let showMotion: () -> Void

    var body: some View {
        // The layer cannot go away while this is open, but a view may outlive its data.
        if model.pattern.tracks.indices.contains(layer) {
            let track = model.pattern.tracks[layer]
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Mute", isOn: Binding(get: { track.muted }, set: { model.setMuted($0, layer: layer) }))
                    .accessibilityIdentifier("layer-mute")
                Text("Volume")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { Double(track.volume) }, set: { model.setVolume($0, layer: layer) }),
                    in: 0...1
                )
                .accessibilityLabel("Volume")
                .accessibilityIdentifier("layer-volume")
                Text("Echo")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { Double(track.echo ?? 0) }, set: { model.setEcho($0, layer: layer) }),
                    in: 0...1
                )
                .accessibilityLabel("Echo")
                .accessibilityIdentifier("layer-echo")
                // A menu, not a row of segments: there are more sounds than a row holds.
                LabeledContent(track.lens == .synth ? "Sound" : "Kit") {
                    Picker(
                        track.lens == .synth ? "Sound" : "Kit",
                        selection: Binding(get: { track.patch }, set: { model.setPatch($0, layer: layer) })
                    ) {
                        let names = track.lens == .synth ? SynthPatch.all.map(\.name) : DrumKit.all.map(\.name)
                        ForEach(names.indices, id: \.self) { index in
                            Text(names[index]).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier(track.lens == .synth ? "layer-patch" : "layer-kit")
                }
                if track.lens == .synth {
                    let semitones = track.transpose ?? 0
                    Stepper(
                        value: Binding(get: { semitones }, set: { model.setTranspose($0, layer: layer) }),
                        in: PlayPattern.transposeRange
                    ) {
                        LabeledContent("Transpose") {
                            Text(semitones == 0 ? "0" : semitones > 0 ? "+\(semitones)" : "\(semitones)")
                                .monospacedDigit()
                        }
                    }
                    .accessibilityValue(
                        semitones == 0
                            ? "None" : "\(abs(semitones)) \(abs(semitones) == 1 ? "semitone" : "semitones") \(semitones > 0 ? "up" : "down")")
                    .accessibilityIdentifier("layer-transpose")
                }
                HStack {
                    Button("Edit steps", systemImage: "square.grid.3x3", action: editSteps)
                        .accessibilityIdentifier("layer-steps")
                    // A texture already has the surface in its pads' place.
                    if track.lens == .synth, !model.pattern.isTexture(layer) {
                        Button("Motion", systemImage: "hand.draw", action: showMotion)
                            .accessibilityIdentifier("layer-motion")
                            .accessibilityHint("Swaps the pads for a surface that sweeps the layer's filter")
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
            .frame(width: 300)
            // The toggle, the sliders and the buttons in the layer's colour, as its chip.
            .tint(model.pattern.layerTints[layer].color)
        }
    }
}
