/// Which step of the grid a tap belongs to.
public enum PlayGrid {
    /// The step whose frame is nearest `heardFrame` (frames into the loop of what the player was
    /// hearing when they tapped), measured round the loop, so a tap just before the loop's end
    /// belongs to step 0. Swung steps are judged by where they actually sound.
    public static func place(heardFrame: Double, timing: PlayTiming) -> Int {
        let count = timing.stepCount
        guard count > 0, timing.loopFrames > 0 else { return 0 }
        let length = Double(timing.loopFrames)
        let around = Int((heardFrame / timing.framesPerStep).rounded(.down))
        var best = 0
        var bestDistance = Double.infinity
        for candidate in (around - 1)...(around + 1) {
            let step = ((candidate % count) + count) % count
            let apart = abs(Double(timing.triggerFrame(step)) - heardFrame).truncatingRemainder(dividingBy: length)
            let distance = min(apart, length - apart)
            if distance < bestDistance {
                best = step
                bestDistance = distance
            }
        }
        return best
    }
}
