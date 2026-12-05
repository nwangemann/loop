import Foundation

/// What a saved loop is called. With no name of the player's it goes by its key in the list and
/// by "C major 120 BPM 2026-12-04" when shared; a name the player gives replaces both.
public enum LoopName {
    /// Longest name kept, in characters.
    public static let maximumLength = 60

    /// The name as typed, ready to keep: spaces and line breaks at either end dropped, runs of
    /// white space made one space, cut to `maximumLength`. Nil when nothing is left, which puts
    /// the loop back to its default name.
    public static func cleaned(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        let joined = words.joined(separator: " ")
        return String(joined.prefix(maximumLength)).trimmingCharacters(in: .whitespaces)
    }

    /// The list's heading: the player's name, else the key, else a dash.
    public static func title(name: String?, keyName: String?) -> String {
        name ?? keyName ?? "—"
    }

    /// A saved pattern's heading: the player's name, else its meter and tempo, "4/4 at 100 BPM".
    public static func patternTitle(name: String?, meter: String, tempo: Double) -> String {
        name ?? "\(meter) at \(Int(tempo.rounded())) BPM"
    }

    /// What a shared copy is called: the player's name, else key, tempo and date. Made safe as a
    /// file name ("/" and ":" become "-").
    public static func shareName(name: String?, keyName: String?, tempo: Double?, created: Date) -> String {
        let base: String
        if let name {
            base = name
        } else {
            let tempo = tempo.map { "\(Int($0.rounded())) BPM" }
            let date = created.formatted(.iso8601.year().month().day())
            base = [keyName, tempo, date].compactMap(\.self).joined(separator: " ")
        }
        return base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }
}
