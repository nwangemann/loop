import os

/// Where the app records what went wrong, for Console and `log stream`. Failures the player can
/// act on are also shown on screen; these lines are for whoever debugs the rest.
///
/// `log stream --predicate 'subsystem == "app.loop.Loop"' --level debug`
enum Log {
    private static let subsystem = "app.loop.Loop"

    /// The audio session and engine: starting, breaks, cutting a loop.
    static let audio = Logger(subsystem: subsystem, category: "audio")
    /// The analysis script and its results.
    static let analysis = Logger(subsystem: subsystem, category: "analysis")
    /// Saved loops: the store, their audio files and the files laid out for sharing.
    static let library = Logger(subsystem: subsystem, category: "library")
}
