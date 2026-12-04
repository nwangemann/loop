import Foundation
import LoopCore
import SwiftData

/// A loop the player kept. The audio is a WAV file beside the store (loops are megabytes); the
/// record holds what is needed to read it again the same way, and what the list shows without
/// analysing it. The analysis itself is not stored: it is rebuilt from the audio on opening, so a
/// newer analysis script reads old loops anew (ADR 0003).
@Model
final class SavedLoop {
    @Attribute(.unique) var id: UUID
    var created: Date
    /// Name of the audio file in the library's folder.
    var fileName: String
    /// Seconds.
    var duration: Double
    /// The reading the player last chose: beats in the loop and beats in a bar. Nil lets the
    /// analysis choose.
    var beats: Int?
    var beatsPerBar: Int?
    /// JSON of `Corrections`.
    var corrections: Data
    var keyName: String?
    var tempo: Double?
    var chordNames: [String]
    /// JSON of the latest `LoopLabels`, shared beside the audio (ADR 0004).
    var labels: Data?

    init(id: UUID = UUID(), created: Date = .now, fileName: String, duration: Double) {
        self.id = id
        self.created = created
        self.fileName = fileName
        self.duration = duration
        corrections = Data()
        chordNames = []
    }

    /// Take the reading, corrections and summary of `analysis`.
    func update(from analysis: LoopAnalysis, corrections: Corrections) {
        beats = analysis.beats?.count
        beatsPerBar = analysis.beatsPerBar
        self.corrections = (try? JSONEncoder().encode(corrections)) ?? Data()
        keyName = analysis.keys?.first?.name
        tempo = analysis.tempo
        chordNames = (analysis.chords ?? []).map(\.name)
        labels = analysis.truth.flatMap { try? JSONEncoder().encode($0) }
    }

    /// "C major 120 BPM 2026-12-04": what a shared copy is called.
    var shareName: String {
        let tempo = tempo.map { "\(Int($0.rounded())) BPM" }
        let date = created.formatted(.iso8601.year().month().day())
        return [keyName, tempo, date].compactMap(\.self).joined(separator: " ")
            .replacingOccurrences(of: "/", with: "-")
    }

    var savedCorrections: Corrections {
        (try? JSONDecoder().decode(Corrections.self, from: corrections)) ?? Corrections()
    }
}

/// Where saved loops live: the SwiftData store and a folder of audio files.
@MainActor
final class LoopLibrary {
    let container: ModelContainer
    let folder: URL
    var context: ModelContext { container.mainContext }
    /// The files last laid out for sharing each loop, with the name and labels they were made
    /// from. Views ask for them on every render; this keeps that free of file work.
    private var shared: [UUID: (name: String, labels: Data?, files: [URL])] = [:]

    /// `inMemory` (`-inMemoryStore 1`) gives an empty store and a scratch folder, for UI tests.
    init(inMemory: Bool = UserDefaults.standard.bool(forKey: "inMemoryStore")) throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        container = try ModelContainer(for: SavedLoop.self, configurations: configuration)
        let base =
            inMemory
            ? FileManager.default.temporaryDirectory.appendingPathComponent("Loops-\(UUID().uuidString)")
            : URL.applicationSupportDirectory.appendingPathComponent("Loops")
        folder = base
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func url(of loop: SavedLoop) -> URL {
        folder.appendingPathComponent(loop.fileName)
    }

    /// Write `audio` and a record for it.
    func save(_ audio: Audio, analysis: LoopAnalysis, corrections: Corrections) throws -> SavedLoop {
        let id = UUID()
        let loop = SavedLoop(id: id, fileName: "\(id.uuidString).wav", duration: audio.duration)
        try LoopFile.write(audio, to: url(of: loop))
        loop.update(from: analysis, corrections: corrections)
        context.insert(loop)
        try context.save()
        return loop
    }

    func audio(of loop: SavedLoop) throws -> Audio {
        try LoopFile.read(url(of: loop))
    }

    /// Remove the record, its audio and any copy laid out for sharing (the shared WAV is a hard
    /// link, which would otherwise keep the audio on disk).
    func delete(_ loop: SavedLoop) {
        try? FileManager.default.removeItem(at: url(of: loop))
        try? FileManager.default.removeItem(at: shareFolder(for: loop))
        shared[loop.id] = nil
        context.delete(loop)
        try? context.save()
    }

    /// What the share sheet sends for `loop`: its audio and, when it has them, its labels, under
    /// its share name, in a temporary folder of its own. The audio is linked, not copied, and is
    /// only made again when the name changes; the labels are written again only when they change.
    /// Nothing is sent by the app: the system's sheet sends them where the player chooses
    /// (ADR 0004).
    func shareFiles(for loop: SavedLoop) -> [URL] {
        let name = loop.shareName
        if let last = shared[loop.id], last.name == name, last.labels == loop.labels { return last.files }
        let manager = FileManager.default
        let folder = shareFolder(for: loop)
        let audio = folder.appendingPathComponent("\(name).wav")
        if !manager.fileExists(atPath: audio.path) {
            try? manager.removeItem(at: folder)
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
            if (try? manager.linkItem(at: url(of: loop), to: audio)) == nil {
                try? manager.copyItem(at: url(of: loop), to: audio)
            }
        }
        var files = [audio]
        if let data = loop.labels,
            let labels = try? JSONDecoder().decode(LoopLabels.self, from: data),
            let json = try? labels.json(named: name)
        {
            let url = folder.appendingPathComponent("\(name).json")
            if (try? json.write(to: url)) != nil { files.append(url) }
        }
        shared[loop.id] = (name, loop.labels, files)
        return files
    }

    private func shareFolder(for loop: SavedLoop) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("Share", isDirectory: true)
            .appendingPathComponent(loop.id.uuidString, isDirectory: true)
    }

    func commit() {
        try? context.save()
    }
}

