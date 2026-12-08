import LoopCore
import SwiftUI

/// A surface in the pads' place, opened from a synth layer's settings, that moves the layer's filter (a layer whose sound
/// is a texture always has it, and a finger on it also holds the layer's note): left to right opens it, and
/// bottom to top makes it ring. The sound follows the finger at once; with Record on and the
/// loop playing, the sweep is kept step by step and played back on every pass.
struct MotionSurface: View {
    let model: PlayModel
    let lights: PadLights

    /// Two rows of pads and the gap between them, so the screen does not move when they swap.
    private static let height: CGFloat = 178
    private static let dot: CGFloat = 28

    var body: some View {
        let count = model.motionCount
        let color = model.pattern.layerTints[model.selectedTrack].color
        GeometryReader { proxy in
            // The finger while one is down, else the recorded motion as the loop plays it, else
            // the patch as it is.
            let point = model.motionTouch ?? lights.motion ?? .rest
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.primary.opacity(count > 0 ? 0.2 : 0.1))
                Text("Cutoff")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(8)
                    .accessibilityHidden(true)
                Text("Resonance")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                    .accessibilityHidden(true)
                Circle()
                    .fill(model.motionTouch != nil ? color : color.opacity(count > 0 ? 0.8 : 0.4))
                    .frame(width: Self.dot, height: Self.dot)
                    .position(Self.place(of: point, in: proxy.size))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
            // A drag of no distance begins on touch down, as a pad does.
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { touch in model.motionMoved(Self.point(at: touch.location, in: proxy.size)) }
                    .onEnded { _ in model.motionEnded() })
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement()
        .accessibilityLabel(model.selectedIsTexture ? "Texture" : "Motion")
        .accessibilityValue(count == 0 ? "No motion" : count == 1 ? "Motion on 1 step" : "Motion on \(count) steps")
        .accessibilityHint(
            model.selectedIsTexture
                ? "Hold to sound it. Left to right opens the filter, bottom to top makes it ring"
                : "Left to right opens the filter, bottom to top makes it ring")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .accessibilityAction(named: "Clear motion") { model.clearMotion() }
        .accessibilityIdentifier("motion-surface")
        // Above the surface, so a touch on it goes back to the pads and moves nothing.
        .overlay(alignment: .topTrailing) {
            // A texture has no pads to go back to.
            if !model.selectedIsTexture {
                Button("Pads", systemImage: "square.grid.2x2") { model.showMotion(false) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(color)
                    .padding(8)
                    .accessibilityIdentifier("motion-pads")
            }
        }
        .frame(height: Self.height)
    }

    /// The dot stays whole at the edges, so the surface is read a dot's width inside itself.
    private static func point(at location: CGPoint, in size: CGSize) -> Motion {
        let width = max(1, size.width - dot), height = max(1, size.height - dot)
        let across = min(max((location.x - dot / 2) / width, 0), 1)
        let up = 1 - min(max((location.y - dot / 2) / height, 0), 1)
        return Motion(cutoff: Float(across * 2 - 1), resonance: Float(up))
    }

    private static func place(of point: Motion, in size: CGSize) -> CGPoint {
        let width = max(1, size.width - dot), height = max(1, size.height - dot)
        return CGPoint(
            x: dot / 2 + CGFloat((point.cutoff + 1) / 2) * width, y: dot / 2 + CGFloat(1 - point.resonance) * height)
    }
}
