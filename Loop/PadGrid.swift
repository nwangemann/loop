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
    /// Where the selected layer's recorded motion has its filter now, while the motion surface
    /// is on screen and the loop is playing it.
    var motion: Motion?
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
        let tints = model.pattern.layerTints
        let tint = tints.indices.contains(model.selectedTrack) ? tints[model.selectedTrack].color : Color.secondary
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<names.count / Self.columns, id: \.self) { row in
                GridRow {
                    ForEach(0..<Self.columns, id: \.self) { column in
                        let pad = row * Self.columns + column
                        Pad(
                            name: names[pad], hits: model.pattern.hitCount(track: model.selectedTrack, note: notes[pad]),
                            isLit: lights.lit & (1 << pad) != 0, tint: tint,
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
        HStack(spacing: 6) {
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

            RepeatMenu(model: model)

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

    /// "Eb major" as "Eb", "Eb minor" as "Ebm", and any other scale as its tonic alone.
    private var shortKeyName: String {
        let tonic = String(model.keyName.prefix { $0 != " " })
        return model.pattern.mode == "minor" ? tonic + "m" : tonic
    }

    /// "Eb dorian" as "Eb dor": a scale with a long name, where there is room for some of it.
    private var middleKeyName: String {
        let tonic = String(model.keyName.prefix { $0 != " " })
        let short = [
            "dorian": "dor", "phrygian": "phr", "lydian": "lyd", "mixolydian": "mix", "locrian": "loc",
            "major pentatonic": "pent", "minor pentatonic": "m pent",
        ]
        return short[model.pattern.mode].map { "\(tonic) \($0)" } ?? model.keyName
    }

    @ViewBuilder private var synth: some View {
        let octave = model.pattern.tracks[model.selectedTrack].octave
        Menu {
            // The scale first, then the twelve tonics in it: 108 keys in one list is too many.
            Picker("Scale", selection: Binding(get: { model.pattern.mode }, set: { model.setScale($0) })) {
                ForEach(model.scaleNames, id: \.self) { mode in
                    Text(mode.prefix(1).uppercased() + mode.dropFirst()).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("create-scale")
            Section {
                ForEach(model.keyNames.filter { $0.mode == model.pattern.mode }) { key in
                    Button(key.name) { model.setKey(key) }
                }
            }
        } label: {
            // The whole name where there is room; on a narrow phone "C" or "Ebm".
            ViewThatFits(in: .horizontal) {
                Text(model.keyName)
                Text(middleKeyName)
                Text(shortKeyName)
            }
        }
        .accessibilityLabel(model.keyName)
        .accessibilityIdentifier("create-key")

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

/// Note repeat for the selected layer: a tap turns it on and off, and a long press opens its
/// settings. On a drum layer held pads play again at the rate; on a synth layer the held notes
/// are played one at a time, in the chosen order.
private struct RepeatMenu: View {
    let model: PlayModel

    var body: some View {
        let arp = model.arp
        Menu {
            Picker("Rate", selection: binding(\.rate)) {
                ForEach(Arp.rates, id: \.self) { Text(Arp.rateName($0)).tag($0) }
            }
            if model.selectedIsSynth {
                Picker("Order", selection: binding(\.mode)) {
                    ForEach(Arp.Mode.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Octaves", selection: binding(\.octaves)) {
                    ForEach(Array(Arp.octaveRange), id: \.self) { Text($0 == 1 ? "1 octave" : "\($0) octaves").tag($0) }
                }
            }
        } label: {
            Label("Repeat", systemImage: "repeat")
        } primaryAction: {
            model.toggleRepeat()
        }
        .tint(arp.isOn ? .accentColor : .secondary)
        .accessibilityIdentifier("repeat")
        .accessibilityValue(arp.isOn ? "On, \(Arp.rateName(arp.rate))" : "Off")
        .accessibilityHint("Hold a pad to play it again and again. Touch and hold for the rate")
    }

    /// One setting of the selected layer's repeat. Choosing a setting turns the repeat on.
    private func binding<Value>(_ setting: WritableKeyPath<Arp, Value>) -> Binding<Value> {
        Binding(
            get: { model.arp[keyPath: setting] },
            set: { value in
                var arp = model.arp
                arp[keyPath: setting] = value
                arp.isOn = true
                model.setArp(arp)
            })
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
    /// The colour of the layer that has the pads.
    let tint: Color
    /// Called once as a finger lands, with how hard to play from 0 to 1.
    let down: (Double) -> Void
    let up: () -> Void

    @State private var isDown = false
    /// Counts the touches, so each one sets off the glow and the tap that is felt.
    @State private var touches = 0
    /// Where the last touch landed, and how hard from 0 to 1: the glow starts there, as bright.
    @State private var touchPoint = UnitPoint.center
    @State private var touchLoudness = 0.8

    private static let shape = RoundedRectangle(cornerRadius: 14)
    /// The glow is there almost at once and gone in a fifth of a second.
    private static func glowAnimation(_ phase: Double) -> Animation {
        phase > 0 ? .linear(duration: 0.03) : .easeOut(duration: 0.22)
    }

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .overlay(alignment: .bottomLeading) {
                    Text(name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isDown || isLit ? Color.white : Color.primary.opacity(0.75))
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
                            let loudness = 1 - min(max(touch.startLocation.y / height, 0), 1)
                            touchPoint = UnitPoint(
                                x: min(max(touch.startLocation.x / max(1, proxy.size.width), 0), 1), y: 1 - loudness)
                            touchLoudness = loudness
                            touches += 1
                            down(loudness)
                        }
                        .onEnded { _ in
                            isDown = false
                            up()
                        }
                )
                // A pad with hits in the loop holds more of the colour; one sounding, all of it.
                .modifier(PadSurface(tint: tint, strength: isDown || isLit ? 0.9 : hits > 0 ? 0.45 : 0.2))
                // A touch blooms from where the finger landed, brighter the harder it played.
                .overlay {
                    RadialGradient(
                        colors: [.white.opacity(0.75), tint, tint.opacity(0)], center: touchPoint, startRadius: 0,
                        endRadius: 80
                    )
                    .clipShape(Self.shape)
                    .allowsHitTesting(false)
                    .phaseAnimator([0.0, 1.0], trigger: touches) { glow, phase in
                        glow.opacity(phase * (0.5 + 0.5 * touchLoudness))
                    } animation: {
                        Self.glowAnimation($0)
                    }
                }
                // And the pad throws its colour round itself: for a touch, and while it sounds.
                .background {
                    Self.shape.fill(tint)
                        .blur(radius: 12)
                        .phaseAnimator([0.0, 1.0], trigger: touches) { halo, phase in
                            halo.opacity(max(phase * (0.4 + 0.4 * touchLoudness), isLit ? 0.45 : 0))
                        } animation: {
                            Self.glowAnimation($0)
                        }
                        .animation(.easeOut(duration: 0.2), value: isLit)
                }
                .sensoryFeedback(trigger: touches) { _, _ in
                    .impact(weight: .light, intensity: 0.4 + 0.6 * touchLoudness)
                }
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

/// A pad's face: glass tinted with its layer's colour where the system has glass (iOS 26), and
/// before that a tinted material with a lit edge.
private struct PadSurface: ViewModifier {
    let tint: Color
    /// How much of the colour the pad holds, from 0 to 1.
    let strength: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint.opacity(strength)).interactive(), in: shape)
        } else {
            content.background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(tint.opacity(strength)))
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1))
            }
        }
    }
}
