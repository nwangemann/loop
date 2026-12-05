import LoopCore
import SwiftUI

/// The loop as a circle: one arc per chord, the one sounding now picked out, and a dot that
/// follows the audio round. 12 o'clock is the start of the loop; time runs clockwise.
struct LoopRing: View {
    /// The loop's chords, when it is playing and has been analysed.
    let chords: [LoopAnalysis.Chord]
    let length: Double
    /// Seconds into the loop, or nil when there is no loop.
    let position: Double?

    static let size: CGFloat = 300
    private static let trackRadius: CGFloat = 141
    private static let trackWidth: CGFloat = 18
    private static let nameRadius: CGFloat = 112
    private static let gapDegrees = 2.0
    private static let minimumNamedDegrees = 24.0

    var body: some View {
        // The names are symbols: SwiftUI lays each out once and keeps it while the chords stay the
        // same, so a frame only places them (resolving `Text` in the canvas laid them out every frame).
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let track = Path { $0.addArc(center: centre, radius: Self.trackRadius, startAngle: .zero, endAngle: .degrees(360), clockwise: false) }
            context.stroke(track, with: .color(.primary.opacity(0.14)), lineWidth: Self.trackWidth)

            guard let position, length > 0 else { return }
            let sounding = RingLayout.sounding(chords: chords, at: position)
            for segment in RingLayout.segments(chords: chords, length: length) {
                let span = (segment.end - segment.start) * 360
                guard span > 2 * Self.gapDegrees else { continue }
                let arc = Path {
                    $0.addArc(
                        center: centre, radius: Self.trackRadius,
                        startAngle: Self.angle(segment.start) + .degrees(Self.gapDegrees),
                        endAngle: Self.angle(segment.end) - .degrees(Self.gapDegrees),
                        clockwise: false)
                }
                let isSounding = segment.index == sounding
                context.stroke(arc, with: .color(isSounding ? .accentColor : Color.primary.opacity(0.28)), lineWidth: Self.trackWidth)

                if span >= Self.minimumNamedDegrees, let name = context.resolveSymbol(id: segment.index) {
                    var names = context
                    if !isSounding { names.opacity = 0.7 }
                    let middle = Self.angle((segment.start + segment.end) / 2)
                    names.draw(name, at: Self.point(centre, Self.nameRadius, middle))
                }
            }

            let dot = Self.point(centre, Self.trackRadius, Self.angle(position / length))
            context.fill(Path(ellipseIn: CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14)), with: .color(.primary))
        } symbols: {
            ForEach(chords.indices, id: \.self) { index in
                Text(chords[index].name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .tag(index)
            }
        }
        .frame(width: Self.size, height: Self.size)
        // The ring is a fixed size, so its names stop growing where they would collide.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// A fraction of the loop as an angle on screen: 0 at 12 o'clock, clockwise.
    private static func angle(_ fraction: Double) -> Angle {
        .degrees(fraction * 360 - 90)
    }

    private static func point(_ centre: CGPoint, _ radius: CGFloat, _ angle: Angle) -> CGPoint {
        CGPoint(x: centre.x + radius * cos(angle.radians), y: centre.y + radius * sin(angle.radians))
    }
}
