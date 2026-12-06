/// The kinds of sound a layer can have, as far as the screen tells them apart: every sound of
/// one family is drawn in the same colour, wherever the layer sits in the loop.
public enum SoundFamily: String, Sendable, Equatable, CaseIterable {
    case drums, bass, keys, lead, pad, texture
}

/// How one layer is told from the others on screen: its sound's family and, when layers
/// before it are of the same family, how many (0 for the first). The screen gives each later
/// one a lighter shade of the family's colour.
public struct LayerTint: Sendable, Equatable {
    public var family: SoundFamily
    public var shade: Int

    public init(family: SoundFamily, shade: Int = 0) {
        self.family = family
        self.shade = shade
    }
}

extension PlayPattern.Track {
    /// The family of the layer's sound. A patch out of range counts as the nearest in range,
    /// as it does when it is named.
    public var family: SoundFamily {
        switch lens {
        case .drums: .drums
        case .synth: SynthPatch.all[min(max(patch, 0), SynthPatch.all.count - 1)].family
        }
    }
}

extension PlayPattern {
    /// One tint per layer, in the layers' order.
    public var layerTints: [LayerTint] {
        var seen: [SoundFamily: Int] = [:]
        return tracks.map { track in
            let family = track.family
            let shade = seen[family, default: 0]
            seen[family] = shade + 1
            return LayerTint(family: family, shade: shade)
        }
    }
}
