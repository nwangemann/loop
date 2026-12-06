import LoopCore
import SwiftUI

/// The played loop as a circle, in the manner of Analyze mode's ring: the loop's bars round
/// the outside with a dot that follows the audio, and inside it one ring of dots for each
/// layer, a dot for every step that has a hit. 12 o'clock is the start; time runs clockwise.
/// A layer's dots are in its colour (`LayerPalette`): strongest for the layer that has the pads,
/// fainter for the others, faintest for a muted one, and bright for a moment as each sounds.
struct PlayRing: View {
    let pattern: PlayPattern
    /// The layer that has the pads.
    let selected: Int
    /// Frames into the loop of what is being heard, or nil while the loop is stopped.
    let heardFrame: Double?

    static let size: CGFloat = 230
    private static let trackRadius: CGFloat = 104
    private static let trackWidth: CGFloat = 14
    /// The outermost layer's ring, and the step in to each next one.
    private static let layerRadius: CGFloat = 82
    private static let layerStep: CGFloat = 13
    /// A dot stays lit this long after its step sounds (a tenth of a second).
    static let litFrames = 4800.0

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let timing = pattern.timing
            let length = Double(max(1, timing.loopFrames))
            let track = Path {
                $0.addArc(center: centre, radius: Self.trackRadius, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            }
            context.stroke(track, with: .color(.primary.opacity(0.14)), lineWidth: Self.trackWidth)

            // A tick across the track at each bar line, once there is more than one bar.
            if pattern.bars > 1 {
                for bar in 0..<pattern.bars {
                    let angle = Self.angle(Double(bar) / Double(pattern.bars))
                    var tick = Path()
                    tick.move(to: Self.point(centre, Self.trackRadius - Self.trackWidth / 2, angle))
                    tick.addLine(to: Self.point(centre, Self.trackRadius + Self.trackWidth / 2, angle))
                    context.stroke(tick, with: .color(.primary.opacity(0.35)), lineWidth: 2)
                }
            }

            let tints = pattern.layerTints
            for (layer, track) in pattern.tracks.enumerated() {
                let radius = Self.layerRadius - CGFloat(layer) * Self.layerStep
                let colour = tints[layer].color
                let rest = colour.opacity(track.muted ? 0.22 : layer == selected ? 0.95 : 0.6)
                if layer == selected {
                    // A faint line where the pads' layer goes round, there before its first hit.
                    let guide = Path {
                        $0.addArc(center: centre, radius: radius, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
                    }
                    context.stroke(guide, with: .color(colour.opacity(0.3)), lineWidth: 1)
                }
                for (step, hits) in track.steps.enumerated() where !hits.isEmpty {
                    let frame = Double(timing.triggerFrame(step))
                    var since = (heardFrame ?? -1) - frame
                    if heardFrame != nil, since < 0 { since += length }
                    // A muted layer is not heard, so its dots do not light.
                    let lit = heardFrame != nil && !track.muted && since >= 0 && since < Self.litFrames
                    let dot = Self.point(centre, radius, Self.angle(frame / length))
                    let half: CGFloat = lit ? 5 : 3.5
                    context.fill(
                        Path(ellipseIn: CGRect(x: dot.x - half, y: dot.y - half, width: 2 * half, height: 2 * half)),
                        with: .color(lit ? colour : rest))
                }
            }

            guard let heardFrame else { return }
            let head = Self.point(centre, Self.trackRadius, Self.angle(heardFrame / length))
            context.fill(Path(ellipseIn: CGRect(x: head.x - 6, y: head.y - 6, width: 12, height: 12)), with: .color(.primary))
        }
        .frame(width: Self.size, height: Self.size)
    }

    /// A fraction of the loop as an angle on screen: 0 at 12 o'clock, clockwise.
    private static func angle(_ fraction: Double) -> Angle {
        .degrees(fraction * 360 - 90)
    }

    private static func point(_ centre: CGPoint, _ radius: CGFloat, _ angle: Angle) -> CGPoint {
        CGPoint(x: centre.x + radius * cos(angle.radians), y: centre.y + radius * sin(angle.radians))
    }
}
