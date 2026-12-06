import Testing

@testable import LoopCore

@Suite struct PlayTintTests {
    private func pattern(_ patches: [Int?]) -> PlayPattern {
        var pattern = PlayPattern()
        pattern.tracks = patches.map { patch in
            patch.map { PlayPattern.Track(lens: .synth, patch: $0, stepCount: pattern.stepCount) }
                ?? PlayPattern.Track(lens: .drums, stepCount: pattern.stepCount)
        }
        return pattern
    }

    private func patch(_ name: String) -> Int { SynthPatch.all.firstIndex { $0.name == name }! }

    @Test func aNewLoopsLayersAreFourFamilies() {
        var pattern = PlayPattern()
        while pattern.nextTrack != nil { pattern = pattern.addingTrack() }
        #expect(pattern.layerTints.map(\.family) == [.drums, .bass, .keys, .lead])
        #expect(pattern.layerTints.allSatisfy { $0.shade == 0 })
    }

    /// The colour is the sound's, not the place's: a bass is a bass in any layer.
    @Test func aFamilyIsTheSameInAnyLayer() {
        let bass = patch("Bass"), keys = patch("Keys")
        #expect(pattern([nil, bass, keys]).layerTints[1] == LayerTint(family: .bass))
        #expect(pattern([nil, keys, bass]).layerTints[2] == LayerTint(family: .bass))
    }

    @Test func laterLayersOfAFamilyTakeTheNextShades() {
        let tints = pattern([nil, patch("Bass"), patch("Keys"), patch("Sub")]).layerTints
        #expect(tints[1] == LayerTint(family: .bass, shade: 0))
        #expect(tints[2] == LayerTint(family: .keys, shade: 0))
        #expect(tints[3] == LayerTint(family: .bass, shade: 1))
        #expect(pattern([patch("Pad"), patch("Pad"), patch("Strings")]).layerTints.map(\.shade) == [0, 1, 2])
    }

    @Test func everySoundHasItsFamily() {
        let families = Dictionary(uniqueKeysWithValues: SynthPatch.all.map { ($0.name, $0.family) })
        #expect(
            families == [
                "Pluck": .keys, "Bass": .bass, "Lead": .lead, "Pad": .pad, "Keys": .keys, "Sub": .bass,
                "Organ": .keys, "Strings": .pad, "E-piano": .keys, "Bell": .lead, "Wind": .texture,
                "Drone": .texture,
            ])
        #expect(SynthPatch.all.allSatisfy { $0.isTexture == ($0.family == .texture) })
    }

    @Test func aPatchOutOfRangeStillHasAFamily() {
        #expect(pattern([99]).layerTints == [LayerTint(family: .texture)])
        #expect(pattern([-3]).layerTints == [LayerTint(family: .keys)])
    }
}
