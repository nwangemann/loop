import LoopCore
import SwiftUI

/// The selected layer as a grid: a row for each pad (the drums, or the notes of the key from the
/// layer's octave), a column for each step, one bar at a time. A tap turns a step on or off; a
/// drag up or down on a step sets how hard it plays. The loop goes on playing underneath.
struct StepEditor: View {
    let model: PlayModel
    @Environment(\.dismiss) private var dismiss
    @State private var bar = 0
    @State private var filling = false

    var body: some View {
        let pattern = model.pattern
        let stepsPerBar = pattern.meter.stepsPerBar
        let shown = min(bar, pattern.bars - 1)
        let names = model.padNames
        let notes = model.padNotes
        let color = pattern.layerTints[model.selectedTrack].color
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
                                    color: color,
                                    startsBeat: column.isMultiple(of: pattern.meter.stepsPerBeat),
                                    toggle: { model.toggleStep(note: notes[pad], step: step) },
                                    setVelocity: { model.setStepVelocity($0, note: notes[pad], step: step) },
                                    setChance: { model.setStepChance($0, note: notes[pad], step: step) },
                                    setRatchet: { model.setStepRatchet($0, note: notes[pad], step: step) }
                                )
                                .accessibilityIdentifier("step-\(pad)-\(step)")
                            }
                        }
                    }
                }
                Text(
                    "Tap a step to turn it on or off. Drag up or down on it to play it harder or softer. "
                        + "Hold it for its chance and repeats."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Fill", systemImage: "circle.grid.cross") { filling = true }
                        .disabled(notes.isEmpty)
                        .accessibilityIdentifier("fill")
                        .popover(isPresented: $filling, arrowEdge: .top) {
                            FillPanel(model: model, names: names, notes: notes)
                                .presentationCompactAdaptation(.popover)
                        }
                    Button("Evolve", systemImage: "dice") { model.evolve() }
                        .disabled(!model.canEvolve)
                        .accessibilityIdentifier("evolve")
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
            }
            .padding(16)
            // The editor works on the scene on screen; once there are two, it says which.
            .navigationTitle(
                "\(pattern.trackName(model.selectedTrack)) steps"
                    + (pattern.hasScenes ? ", scene \(PlayPattern.sceneNames[pattern.sceneIndex])" : ""))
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
        // The editor is the layer's: its buttons take the layer's colour, as its chip does.
        .tint(color)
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

/// Fill: one pad's row written as an even rhythm, so many hits to the bar, in every bar. Each
/// change is heard at once; the whole visit is one undo.
private struct FillPanel: View {
    let model: PlayModel
    let names: [String]
    let notes: [UInt8]
    @State private var pad = 0
    @State private var hits = 0
    @State private var shift = 0

    var body: some View {
        let steps = model.pattern.meter.stepsPerBar
        VStack(alignment: .leading, spacing: 14) {
            Picker("Pad", selection: $pad) {
                ForEach(notes.indices, id: \.self) { Text(names[$0]).tag($0) }
            }
            .accessibilityIdentifier("fill-pad")
            Stepper(value: written($hits), in: 0...steps) {
                Text(hits == 1 ? "1 hit a bar" : "\(hits) hits a bar").monospacedDigit()
            }
            .accessibilityIdentifier("fill-hits")
            Stepper(value: written($shift), in: 0...(steps - 1)) {
                Text(shift == 0 ? "From the first step" : shift == 1 ? "1 step later" : "\(shift) steps later")
                    .monospacedDigit()
            }
            .accessibilityIdentifier("fill-shift")
            Text("Spreads the hits evenly over the bar, in place of what the pad had.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 300)
        // A pad starts from what it has; nothing is written until a stepper is pressed.
        .onAppear { hits = model.fillCount(note: notes[pad]) }
        .onChange(of: pad) { _, pad in
            shift = 0
            hits = model.fillCount(note: notes[pad])
        }
    }

    /// A stepper's value, which writes the rhythm to the loop when the player changes it.
    private func written(_ value: Binding<Int>) -> Binding<Int> {
        Binding(
            get: { value.wrappedValue },
            set: {
                value.wrappedValue = $0
                model.fill(note: notes[pad], hits: hits, shift: shift)
            })
    }
}

/// One step's chance of playing and the times it sounds.
private struct StepDetail: View {
    let title: String
    let hit: Hit
    let setChance: (Int) -> Void
    let setRatchet: (Int) -> Void

    private static let chances = [25, 50, 75, 100]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text("Chance").font(.subheadline).foregroundStyle(.secondary)
            Picker("Chance", selection: Binding(get: { Self.nearest(hit.chance) }, set: { setChance($0) })) {
                ForEach(Self.chances, id: \.self) { Text($0 == 100 ? "Always" : "\($0)%").tag($0) }
            }
            .accessibilityIdentifier("step-chance")
            Text("Repeats in the step").font(.subheadline).foregroundStyle(.secondary)
            Picker("Repeats", selection: Binding(get: { hit.sounds }, set: { setRatchet($0) })) {
                ForEach(1...Hit.ratchetRange.upperBound, id: \.self) { Text("\($0)×").tag($0) }
            }
            .accessibilityIdentifier("step-ratchet")
        }
        .pickerStyle(.segmented)
        .padding(16)
        .frame(width: 280)
    }

    /// The choice nearest a hit's chance: a pattern from elsewhere may hold any number.
    private static func nearest(_ chance: UInt8?) -> Int {
        guard let chance else { return 100 }
        return chances.min { abs($0 - Int(chance)) < abs($1 - Int(chance)) } ?? 100
    }
}

/// One step of one row. Lit when it has a hit, brighter the harder the hit; hollow when the hit
/// has a chance of not playing, and cut into as many pieces as it sounds.
private struct StepCell: View {
    let name: String
    let step: Int
    let hit: Hit?
    /// The layer's colour, which a step with a hit is lit in.
    let color: Color
    /// The first step of a beat, drawn a little darker so the beats can be counted.
    let startsBeat: Bool
    let toggle: () -> Void
    let setVelocity: (Int) -> Void
    let setChance: (Int) -> Void
    let setRatchet: (Int) -> Void

    /// The step's chance and repeats are open.
    @State private var showsDetail = false
    /// Waits to see whether a touch is a hold.
    @State private var holding: Task<Void, Never>?
    /// A hold opened the detail: the rest of that touch does nothing.
    @State private var spent = false

    /// A finger is on the cell: whether it found a hit there, that hit's velocity, and whether
    /// the finger has moved far enough to be setting the velocity.
    @State private var touch: (wasOn: Bool, velocity: Int, dragged: Bool)?

    /// Points a finger moves before a touch is a drag, and velocity gained for each point after.
    private static let slop = 8.0
    private static let velocityPerPoint = 1.5
    private static let holdSeconds = 0.45

    var body: some View {
        shape
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !spent else { return }
                        if touch == nil {
                            // An empty step turns on as the finger lands, so a drag can go
                            // straight on to set how hard it plays.
                            touch = (hit != nil, Int(hit?.velocity ?? 100), false)
                            if hit == nil { toggle() }
                            holding = Task {
                                try? await Task.sleep(for: .seconds(Self.holdSeconds))
                                guard !Task.isCancelled, let touch, !touch.dragged else { return }
                                self.touch = nil
                                spent = true
                                showsDetail = true
                            }
                        }
                        guard let now = touch, now.dragged || abs(drag.translation.height) > Self.slop else { return }
                        touch?.dragged = true
                        holding?.cancel()
                        setVelocity(now.velocity - Int(drag.translation.height * Self.velocityPerPoint))
                    }
                    .onEnded { _ in
                        // A tap on a step that was on turns it off; a drag leaves it on.
                        holding?.cancel()
                        if let touch, touch.wasOn, !touch.dragged { toggle() }
                        touch = nil
                        spent = false
                    }
            )
            .popover(isPresented: $showsDetail) {
                if let hit {
                    StepDetail(title: "\(name), step \(step + 1)", hit: hit, setChance: setChance, setRatchet: setRatchet)
                        .presentationCompactAdaptation(.popover)
                }
            }
            // A touch the popover took over may never be told it ended.
            .onChange(of: showsDetail) { _, shown in
                if !shown {
                    touch = nil
                    spent = false
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(name), step \(step + 1)")
            .accessibilityValue(hit.map(Self.value) ?? "Off")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .accessibilityAdjustableAction { direction in
                guard let hit else { return }
                setVelocity(Int(hit.velocity) + (direction == .increment ? 10 : -10))
            }
            .accessibilityAction(named: "Chance and repeats") { if hit != nil { showsDetail = true } }
    }

    /// "On, velocity 100", and for a hit that has them ", 50% chance, 3 times".
    private static func value(_ hit: Hit) -> String {
        var parts = ["On", "velocity \(hit.velocity)"]
        if let chance = hit.chance { parts.append("\(chance)% chance") }
        if hit.sounds > 1 { parts.append("\(hit.sounds) times") }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private var shape: some View {
        if let hit, hit.chance != nil || hit.sounds > 1 {
            HStack(spacing: 1.5) {
                ForEach(0..<hit.sounds, id: \.self) { _ in
                    if hit.chance == nil {
                        RoundedRectangle(cornerRadius: 3).fill(fill)
                    } else {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(fill.opacity(0.25))
                            .strokeBorder(fill, lineWidth: 1.5)
                    }
                }
            }
        } else {
            RoundedRectangle(cornerRadius: 4).fill(fill)
        }
    }

    private var fill: Color {
        guard let hit else { return Color.primary.opacity(startsBeat ? 0.16 : 0.08) }
        return color.opacity(0.3 + 0.7 * Double(hit.velocity) / 127)
    }
}
