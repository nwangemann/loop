import AVFAudio

/// The effects a whole pattern shares: an echo that each layer sends to as much as it likes, and
/// a reverb on everything. The values a new pattern has are `PlayEffects()`.
public struct PlayEffects: Sendable, Codable, Equatable {
    /// Steps between a sound and its echo, and between one echo and the next: it keeps time
    /// with the loop at any tempo.
    public var echoSteps: Int
    /// How much of each echo goes round again: 0 is one echo, 0.7 a long tail.
    public var echoFeedback: Float
    /// How much of the sound is the room's, from 0 (none) to 1.
    public var reverb: Float

    public static let echoStepChoices = [2, 3, 4]
    public static let feedbackRange: ClosedRange<Float> = 0...0.7

    public init(echoSteps: Int = 3, echoFeedback: Float = 0.4, reverb: Float = 0) {
        self.echoSteps = Self.echoStepChoices.contains(echoSteps) ? echoSteps : 3
        self.echoFeedback =
            echoFeedback.isFinite
            ? min(max(echoFeedback, Self.feedbackRange.lowerBound), Self.feedbackRange.upperBound) : 0.4
        self.reverb = reverb.isFinite ? min(max(reverb, 0), 1) : 0
    }
}

extension PlayPattern {
    /// The pattern's effects, set or not.
    public var fx: PlayEffects { effects ?? PlayEffects() }

    /// The pattern with other effects, each held within its range. Effects as a new pattern
    /// has them are not kept at all, so two patterns that sound alike are equal.
    public func withEffects(_ new: PlayEffects) -> PlayPattern {
        let whole = PlayEffects(echoSteps: new.echoSteps, echoFeedback: new.echoFeedback, reverb: new.reverb)
        var pattern = self
        pattern.effects = whole == PlayEffects() ? nil : whole
        return pattern
    }

    /// Some layer sends to the echo.
    public var hasEcho: Bool { tracks.contains { ($0.echo ?? 0) > 0 } }
}

/// The play mode's reverb: a system reverb unit after the engine's node. The app plays through
/// one and the bounce renders through one, set the same way, so an export sounds as the loop did.
public enum PlayReverb {
    /// The unit's mix, in a hundred, with the reverb all the way up. The unit crossfades, so
    /// more room is less of the sound itself: past this the loop goes distant.
    public static let fullMix: Float = 40

    public static func unit(amount: Float) -> AVAudioUnitReverb {
        let unit = AVAudioUnitReverb()
        unit.loadFactoryPreset(.mediumHall)
        set(unit, amount: amount)
        return unit
    }

    /// With none asked for the unit is stepped round, and the sound is the engine's own.
    public static func set(_ unit: AVAudioUnitReverb, amount: Float) {
        let amount = amount.isFinite ? min(max(amount, 0), 1) : 0
        unit.wetDryMix = amount * fullMix
        unit.bypass = amount == 0
    }
}
