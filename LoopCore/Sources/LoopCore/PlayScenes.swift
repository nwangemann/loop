/// A loop's two scenes, A and B: two sets of every layer's steps and motion under one tempo,
/// meter, length, key, set of layers and effects. The pattern keeps the scene on screen in
/// `tracks` and the other in `other`, so showing a scene is an exchange of the two.
extension PlayPattern {
    public static let sceneNames = ["A", "B"]

    /// The scene on screen: 0 for A, 1 for B.
    public var sceneIndex: Int { scene == 1 && other != nil ? 1 : 0 }

    /// The loop has a second scene.
    public var hasScenes: Bool { other != nil }

    /// The pattern with a second scene, which starts as a copy of the one on screen. Unchanged
    /// when it has one already.
    public func withSecondScene() -> PlayPattern {
        guard other == nil else { return self }
        var pattern = self
        pattern.other = tracks.map { Part(steps: $0.steps, motion: $0.motion) }
        return pattern
    }

    /// The pattern with scene `index` on screen. A loop with one scene has only A to show:
    /// `switchingScene` is what gives it a B.
    public func showingScene(_ index: Int) -> PlayPattern {
        guard let other, index != sceneIndex, Self.sceneNames.indices.contains(index), other.count == tracks.count
        else { return self }
        var pattern = self
        pattern.other = tracks.map { Part(steps: $0.steps, motion: $0.motion) }
        for track in pattern.tracks.indices {
            pattern.tracks[track].steps = other[track].steps
            pattern.tracks[track].motion = other[track].motion
        }
        pattern.scene = index == 1 ? 1 : nil
        return pattern
    }

    /// The pattern with its other scene on screen. The first time, the other scene is made as
    /// a copy of this one, so the loop goes on as it was until the copy is changed.
    public func switchingScene() -> PlayPattern {
        withSecondScene().showingScene(1 - sceneIndex)
    }
}
