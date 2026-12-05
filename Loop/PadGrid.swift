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
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<names.count / Self.columns, id: \.self) { row in
                GridRow {
                    ForEach(0..<Self.columns, id: \.self) { column in
                        let pad = row * Self.columns + column
                        Pad(
                            name: names[pad], hits: model.pattern.hitCount(track: model.selectedTrack, note: UInt8(pad)),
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
