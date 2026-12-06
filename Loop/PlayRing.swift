import LoopCore
import QuartzCore
import SwiftUI

/// The last few taps on the pads, for the ring to answer each with a ripple. A fixed handful:
/// a new tap takes the oldest one's place.
@MainActor
final class RingTaps {
    struct Tap {
        var layer = 0
        /// Where in the loop the ripple is, from 0 to 1.
        var fraction = 0.0
        var loudness = 0.0
        /// When the finger landed, on `CACurrentMediaTime`'s clock.
        var time = -Double.infinity
    }

    /// Seconds a ripple lasts.
    static let life = 0.45
    private var taps = [Tap](repeating: Tap(), count: 8)
    private var next = 0

    func add(layer: Int, fraction: Double, loudness: Double) {
        taps[next] = Tap(layer: layer, fraction: fraction, loudness: loudness, time: CACurrentMediaTime())
        next = (next + 1) % taps.count
    }

    /// The taps still rippling, each with how far through its life it is, from 0 to 1.
    func live() -> [(tap: Tap, progress: Double)] {
        let now = CACurrentMediaTime()
        return taps.compactMap { tap in
            let age = now - tap.time
            return age >= 0 && age < Self.life ? (tap, age / Self.life) : nil
        }
    }
}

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
    /// The taps to answer with ripples; nil for none.
    var taps: RingTaps?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size: CGFloat = 230
    private static let trackRadius: CGFloat = 104
    private static let trackWidth: CGFloat = 14
    /// The outermost layer's ring, and the step in to each next one.
    private static let layerRadius: CGFloat = 82
    private static let layerStep: CGFloat = 13
    /// A dot stays lit this long after its step sounds (a tenth of a second).
    static let litFrames = 4800.0
    /// And its glow takes this long to die away (a quarter of a second).
    private static let glowFrames = 12_000.0

    var body: some View {
        // Ripples move, so they are left out when the person has asked for less motion; and
        // they are only drawn while the ring is being redrawn, which is while the loop plays.
        let ripples = heardFrame == nil || reduceMotion ? [] : taps?.live() ?? []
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
                    // A muted layer is not heard, so its dots do not light. A dot that sounds is
                    // at its brightest at once and fades, with a halo round it that fades too.
                    let sounding = heardFrame != nil && !track.muted && since >= 0 && since < Self.glowFrames
                    let glow = sounding ? 1 - since / Self.glowFrames : 0
                    let dot = Self.point(centre, radius, Self.angle(frame / length))
                    if glow > 0 {
                        context.fill(Self.circle(dot, 5 + 6 * glow), with: .color(colour.opacity(0.3 * glow)))
                    }
                    let half = 3.5 + 1.5 * glow
                    context.fill(Self.circle(dot, half), with: .color(rest))
                    if glow > 0 { context.fill(Self.circle(dot, half), with: .color(colour.opacity(glow))) }
                }
            }

            // A tap's ripple: a circle that opens from where the tap is on its layer and fades.
            for (tap, progress) in ripples where tints.indices.contains(tap.layer) {
                let radius = Self.layerRadius - CGFloat(tap.layer) * Self.layerStep
                let at = Self.point(centre, radius, Self.angle(tap.fraction))
                let eased = 1 - (1 - progress) * (1 - progress)
                let strength = (1 - progress) * (0.5 + 0.5 * tap.loudness)
                let colour = tints[tap.layer].color
                context.fill(Self.circle(at, 6 + 10 * eased), with: .color(colour.opacity(0.25 * strength)))
                context.stroke(
                    Self.circle(at, 5 + 20 * eased), with: .color(colour.opacity(0.9 * strength)), lineWidth: 2)
            }

            guard let heardFrame else { return }
            let head = Self.point(centre, Self.trackRadius, Self.angle(heardFrame / length))
            context.fill(Path(ellipseIn: CGRect(x: head.x - 6, y: head.y - 6, width: 12, height: 12)), with: .color(.primary))
        }
        .frame(width: Self.size, height: Self.size)
    }

    private static func circle(_ centre: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// A fraction of the loop as an angle on screen: 0 at 12 o'clock, clockwise.
    private static func angle(_ fraction: Double) -> Angle {
        .degrees(fraction * 360 - 90)
    }

    private static func point(_ centre: CGPoint, _ radius: CGFloat, _ angle: Angle) -> CGPoint {
        CGPoint(x: centre.x + radius * cos(angle.radians), y: centre.y + radius * sin(angle.radians))
    }
}
