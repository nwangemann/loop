/// The patterns a player can go back to: each edit remembers the pattern before it, up to a
/// limit, after which the oldest is forgotten.
public struct PlayHistory: Sendable, Equatable {
    public static let defaultLimit = 50

    public let limit: Int
    private var patterns: [PlayPattern] = []
    /// The kind of the latest edit, when it was one of a run (a slider being dragged).
    private var run: String?

    public init(limit: Int = PlayHistory.defaultLimit) {
        self.limit = max(1, limit)
    }

    public var canUndo: Bool { !patterns.isEmpty }
    public var count: Int { patterns.count }

    /// Remember `pattern` as it was before an edit. Edits that follow one another with the same
    /// `run` name are one step back between them: only the first is remembered.
    public mutating func remember(_ pattern: PlayPattern, run: String? = nil) {
        defer { self.run = run }
        if let run, run == self.run { return }
        if patterns.count >= limit { patterns.removeFirst(patterns.count - limit + 1) }
        patterns.append(pattern)
    }

    /// The pattern before the latest edit, which is then forgotten; nil when there is none.
    public mutating func undo() -> PlayPattern? {
        run = nil
        return patterns.popLast()
    }
}
