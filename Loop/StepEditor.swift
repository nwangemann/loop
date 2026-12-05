import LoopCore
import SwiftUI

/// The selected layer as a grid: a row for each pad (the drums, or the notes of the key from the
/// layer's octave), a column for each step, one bar at a time. A tap turns a step on or off; a
/// drag up or down on a step sets how hard it plays. The loop goes on playing underneath.
struct StepEditor: View {
    let model: PlayModel
    @Environment(\.dismiss) private var dismiss
    @State private var bar = 0

    var body: some View {
        let pattern = model.pattern
        let stepsPerBar = pattern.meter.stepsPerBar
        let shown = min(bar, pattern.bars - 1)
        let names = model.padNames
        let notes = model.padNotes
        NavigationStack {
            VStack(spacing: 14) {
                if pattern.bars > 1 { pager(shown, of: pattern.bars) }
                Grid(horizontalSpacing: 2, verticalSpacing: 4) {
                    // The lowest pad is the bottom row, as on a piano roll.
                    ForEach(Array(notes.indices.reversed()), id: \.self) { pad in
                        GridRow {
                            Text(names[pad])
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(width: 40, alignment: .leading)
                                .accessibilityHidden(true)
                            ForEach(0..<stepsPerBar, id: \.self) { column in
                                let step = shown * stepsPerBar + column
                                StepCell(
                                    name: names[pad], step: step, hit: model.stepHit(note: notes[pad], step: step),
                                    startsBeat: column.isMultiple(of: pattern.meter.stepsPerBeat),
                                    toggle: { model.toggleStep(note: notes[pad], step: step) },
                                    setVelocity: { model.setStepVelocity($0, note: notes[pad], step: step) }
                                )
                                .accessibilityIdentifier("step-\(pad)-\(step)")
                            }
                        }
                    }
                }
                Text("Tap a step to turn it on or off. Drag up or down on it to play it harder or softer.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("\(pattern.trackName(model.selectedTrack)) steps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                        .disabled(!model.canUndo)
                        .accessibilityIdentifier("steps-undo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("steps-done")
                }
            }
        }
        // A drag on a step must not pull the sheet down.
        .interactiveDismissDisabled()
    }

    private func pager(_ shown: Int, of bars: Int) -> some View {
        HStack(spacing: 16) {
            Button("Previous bar", systemImage: "chevron.left") { bar = shown - 1 }
                .disabled(shown == 0)
                .accessibilityIdentifier("bar-previous")
            Text("Bar \(shown + 1) of \(bars)")
                .font(.subheadline.monospacedDigit())
                .accessibilityIdentifier("bar-readout")
            Button("Next bar", systemImage: "chevron.right") { bar = shown + 1 }
                .disabled(shown >= bars - 1)
                .accessibilityIdentifier("bar-next")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

/// One step of one row. Lit when it has a hit, brighter the harder the hit.
private struct StepCell: View {
    let name: String
    let step: Int
    let hit: Hit?
    /// The first step of a beat, drawn a little darker so the beats can be counted.
    let startsBeat: Bool
    let toggle: () -> Void
    let setVelocity: (Int) -> Void

    /// A finger is on the cell: whether it found a hit there, that hit's velocity, and whether
    /// the finger has moved far enough to be setting the velocity.
    @State private var touch: (wasOn: Bool, velocity: Int, dragged: Bool)?

    /// Points a finger moves before a touch is a drag, and velocity gained for each point after.
    private static let slop = 8.0
    private static let velocityPerPoint = 1.5

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(fill)
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if touch == nil {
                            // An empty step turns on as the finger lands, so a drag can go
                            // straight on to set how hard it plays.
                            touch = (hit != nil, Int(hit?.velocity ?? 100), false)
                            if hit == nil { toggle() }
                        }
                        guard let now = touch, now.dragged || abs(drag.translation.height) > Self.slop else { return }
                        touch?.dragged = true
                        setVelocity(now.velocity - Int(drag.translation.height * Self.velocityPerPoint))
                    }
                    .onEnded { _ in
                        // A tap on a step that was on turns it off; a drag leaves it on.
                        if let touch, touch.wasOn, !touch.dragged { toggle() }
                        touch = nil
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("\(name), step \(step + 1)")
            .accessibilityValue(hit.map { "On, velocity \($0.velocity)" } ?? "Off")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .accessibilityAdjustableAction { direction in
                guard let hit else { return }
                setVelocity(Int(hit.velocity) + (direction == .increment ? 10 : -10))
            }
    }

    private var fill: Color {
        guard let hit else { return Color.primary.opacity(startsBeat ? 0.16 : 0.08) }
        return Color.accentColor.opacity(0.3 + 0.7 * Double(hit.velocity) / 127)
    }
}
