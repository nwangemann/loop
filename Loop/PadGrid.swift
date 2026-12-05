import LoopCore
import SwiftUI

/// The pads whose sounds are in the air: lit for a moment as the loop plays their hits. The
/// screen works it out every frame and sets it only when it changes, so only the pads redraw.
@MainActor
@Observable
final class PadLights {
    /// Bit `n` is pad `n`.
    var lit: UInt8 = 0
    /// The beat of the loop being heard, counted from 0, or nil while the loop is stopped.
    var beat: Int?
}

/// Eight pads in two rows. A pad sounds the moment a finger lands on it, not when it lifts, and
/// several can be played at once.
struct PadGrid: View {
    let model: PlayModel
    let lights: PadLights

    private static let columns = 4

    var body: some View {
        let names = model.padNames
        let notes = model.padNotes
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<names.count / Self.columns, id: \.self) { row in
                GridRow {
                    ForEach(0..<Self.columns, id: \.self) { column in
                        let pad = row * Self.columns + column
                        Pad(
                            name: names[pad], hits: model.pattern.hitCount(track: model.selectedTrack, note: notes[pad]),
                            isLit: lights.lit & (1 << pad) != 0,
                            down: { model.padDown(pad, loudness: $0) }, up: { model.padUp(pad) }
                        )
                        .accessibilityIdentifier("pad-\(pad)")
                    }
                }
            }
        }
    }
}

/// The row above the pads: record, erase and undo, and for a synth layer the key its pads are
/// laid out in and the octave they start from.
struct PadTools: View {
    let model: PlayModel

    var body: some View {
        HStack(spacing: 8) {
            Button("Record", systemImage: model.isRecording ? "record.circle.fill" : "record.circle") {
                model.toggleRecording()
            }
            .tint(model.isRecording ? .accentColor : .secondary)
            .accessibilityIdentifier("record")
            .accessibilityValue(model.isRecording ? "On" : "Off")

            EraseButton(model: model)

            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .disabled(!model.canUndo)
                .accessibilityIdentifier("undo")

            Spacer(minLength: 0)

            if model.selectedIsSynth {
                synth
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .lineLimit(1)
    }

    @ViewBuilder private var synth: some View {
        let octave = model.pattern.tracks[model.selectedTrack].octave
        Menu {
            ForEach(["major", "minor"], id: \.self) { mode in
                Section(mode.capitalized) {
                    ForEach(model.keyNames.filter { $0.mode == mode }) { key in
                        Button(key.name) { model.setKey(key) }
                    }
                }
            }
        } label: {
            Text(model.keyName)
                .minimumScaleFactor(0.8)
        }
        .accessibilityIdentifier("play-key")

        Button("Octave down", systemImage: "minus") { model.shiftOctave(by: -1) }
            .disabled(octave <= PlayPattern.octaveRange.lowerBound)
            .accessibilityIdentifier("octave-down")
        Text("\(octave)")
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityLabel("Octave \(octave)")
            .accessibilityIdentifier("octave-readout")
        Button("Octave up", systemImage: "plus") { model.shiftOctave(by: 1) }
            .disabled(octave >= PlayPattern.octaveRange.upperBound)
            .accessibilityIdentifier("octave-up")
    }
}

/// Erase acts while a finger is on it, so it is a touch, not a button: held, each pad tapped
/// loses its hits; tapped, it arms for the next pad, and tapped again it empties the layer.
private struct EraseButton: View {
    let model: PlayModel

    var body: some View {
        Image(systemName: "eraser.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(model.isErasing ? Color.white : Color.accentColor)
            .frame(width: 40, height: 28)
            .background(model.isErasing ? Color.accentColor : Color.primary.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !model.eraseHeld { model.eraseDown() } }
                    .onEnded { _ in model.eraseUp() }
            )
            .accessibilityElement()
            .accessibilityLabel("Erase")
            .accessibilityValue(model.isErasing ? "On" : "Off")
            .accessibilityHint("Then tap a pad to erase it, or Erase again to empty the layer")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                model.eraseDown()
                model.eraseUp()
            }
            .accessibilityIdentifier("erase")
    }
}

private struct Pad: View {
    let name: String
    /// Times this pad is on the loop's grid.
    let hits: Int
    /// The loop is playing one of its hits now.
    let isLit: Bool
    /// Called once as a finger lands, with how hard to play from 0 to 1.
    let down: (Double) -> Void
    let up: () -> Void

    @State private var isDown = false

    var body: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: 14)
                .fill(isDown || isLit ? Color.accentColor : Color.primary.opacity(hits > 0 ? 0.2 : 0.1))
                .overlay(alignment: .bottomLeading) {
                    Text(name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isDown || isLit ? Color.white : Color.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(8)
                }
                .contentShape(Rectangle())
                // A drag of no distance begins on touch down, which a button's action does not.
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { touch in
                            guard !isDown else { return }
                            isDown = true
                            // Phones do not feel pressure: nearer the top of the pad is louder.
                            let height = max(1, proxy.size.height)
                            down(1 - min(max(touch.startLocation.y / height, 0), 1))
                        }
                        .onEnded { _ in
                            isDown = false
                            up()
                        })
        }
        .frame(height: 84)
        // The name is fixed in a pad of fixed size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(hits == 0 ? "No hits" : hits == 1 ? "1 hit" : "\(hits) hits")
        .accessibilityAddTraits([.isButton, .allowsDirectInteraction])
        .accessibilityAction {
            down(0.8)
            up()
        }
    }
}
