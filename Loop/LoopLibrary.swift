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
    /// The player's name for it; nil goes by the key (`LoopName`).
    var name: String?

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
        do {
            self.corrections = try JSONEncoder().encode(corrections)
        } catch {
            Log.library.error("Corrections did not encode: \(error, privacy: .public)")
        }
        keyName = analysis.keys?.first?.name
        tempo = analysis.tempo
        chordNames = (analysis.chords ?? []).map(\.name)
        do {
            labels = try analysis.truth.map { try JSONEncoder().encode($0) }
        } catch {
            Log.library.error("Labels did not encode: \(error, privacy: .public)")
        }
    }

    /// The list's heading: the player's name, else the key.
    var title: String { LoopName.title(name: name, keyName: keyName) }

    /// What a shared copy is called: the player's name, else "C major 120 BPM 2026-12-04".
    var shareName: String {
        LoopName.shareName(name: name, keyName: keyName, tempo: tempo, created: created)
    }

    /// The corrections as saved; none when the record holds none or they no longer decode.
    var savedCorrections: Corrections {
        guard !corrections.isEmpty else { return Corrections() }
        do {
            return try JSONDecoder().decode(Corrections.self, from: corrections)
        } catch {
            Log.library.error("Saved corrections did not decode: \(error, privacy: .public)")
            return Corrections()
        }
    }
}

/// A pattern the player kept from the play mode. The pattern itself is JSON (`PlayPattern`,
/// a few kilobytes); beside it is what the list shows without decoding it (ADR 0006).
@Model
final class SavedPattern {
    @Attribute(.unique) var id: UUID
    var created: Date
    /// The player's name for it; nil goes by its meter and tempo (`LoopName`).
    var name: String?
    /// JSON of `PlayPattern`.
    var data: Data
    var tempo: Double
    var bars: Int
    /// "4/4".
    var meter: String
    /// The layers' names, "Drums", "Bass".
    var layers: [String]

    init(id: UUID = UUID(), created: Date = .now, pattern: PlayPattern) throws {
        self.id = id
        self.created = created
        data = try pattern.encoded()
        tempo = pattern.tempo
        bars = pattern.bars
        meter = pattern.meter.name
        layers = pattern.tracks.indices.map(pattern.trackName)
    }

    /// Take `pattern` in place of the one held.
    func update(from pattern: PlayPattern) throws {
        data = try pattern.encoded()
        tempo = pattern.tempo
        bars = pattern.bars
        meter = pattern.meter.name
        layers = pattern.tracks.indices.map(pattern.trackName)
    }

    var title: String { LoopName.patternTitle(name: name, meter: meter, tempo: tempo) }
}

/// The play mode's pattern as it was when the app was last used, and the saved pattern it
/// belongs to, if any.
struct WorkingPattern: Codable {
    var pattern: PlayPattern
    var saved: UUID?
}

/// Where saved loops live: the SwiftData store and a folder of audio files.
@MainActor
final class LoopLibrary {
    let container: ModelContainer
    let folder: URL
    private let inMemory: Bool
    var context: ModelContext { container.mainContext }
    /// The files last laid out for sharing each loop, with the name and labels they were made
    /// from. Views ask for them on every render; this keeps that free of file work.
    private var shared: [UUID: (name: String, labels: Data?, files: [URL])] = [:]

    /// The library, or nil (logged) when the store cannot be opened: the app then works without
    /// saved loops.
    static func open() -> LoopLibrary? {
        do {
            return try LoopLibrary()
        } catch {
            Log.library.fault("Saved loops are unavailable: \(error, privacy: .public)")
            return nil
        }
    }

    /// `inMemory` (`-inMemoryStore 1`) gives an empty store and a scratch folder, for UI tests.
    init(inMemory: Bool = UserDefaults.standard.bool(forKey: "inMemoryStore")) throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        container = try ModelContainer(for: SavedLoop.self, SavedPattern.self, configurations: configuration)
        self.inMemory = inMemory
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
        var inserted = false
        do {
            try LoopFile.write(audio, to: url(of: loop))
            loop.update(from: analysis, corrections: corrections)
            context.insert(loop)
            inserted = true
            try context.save()
        } catch {
            Log.library.error("Saving a loop failed: \(error, privacy: .public)")
            // Leave neither half behind.
            if inserted { context.delete(loop) }
            removeIfPresent(url(of: loop))
            throw error
        }
        return loop
    }

    func audio(of loop: SavedLoop) throws -> Audio {
        do {
            return try LoopFile.read(url(of: loop))
        } catch {
            Log.library.error("Audio of saved loop \(loop.id, privacy: .public) did not read: \(error, privacy: .public)")
            throw error
        }
    }

    /// Remove the record, its audio and any copy laid out for sharing (the shared WAV is a hard
    /// link, which would otherwise keep the audio on disk).
    func delete(_ loop: SavedLoop) {
        removeIfPresent(url(of: loop))
        removeIfPresent(shareFolder(for: loop))
        shared[loop.id] = nil
        context.delete(loop)
        do {
            try context.save()
        } catch {
            Log.library.error("Deleting saved loop \(loop.id, privacy: .public) failed: \(error, privacy: .public)")
        }
    }

    /// Remove a file or folder, logging any failure but a missing item.
    private func removeIfPresent(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
        } catch {
            Log.library.error("Could not remove \(url.lastPathComponent, privacy: .public): \(error, privacy: .public)")
        }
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
            removeIfPresent(folder)
            do {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                // A hard link costs no space; a copy is the fallback where linking is refused.
                do {
                    try manager.linkItem(at: url(of: loop), to: audio)
                } catch {
                    try manager.copyItem(at: url(of: loop), to: audio)
                }
            } catch {
                Log.library.error("Could not lay out the audio for sharing: \(error, privacy: .public)")
            }
        }
        var files = [audio]
        if let data = loop.labels {
            do {
                let json = try JSONDecoder().decode(LoopLabels.self, from: data).json(named: name)
                let url = folder.appendingPathComponent("\(name).json")
                try json.write(to: url)
                files.append(url)
            } catch {
                // The audio is still worth sharing on its own.
                Log.library.error("Could not write the labels for sharing: \(error, privacy: .public)")
            }
        }
        shared[loop.id] = (name, loop.labels, files)
        return files
    }

    private func shareFolder(for loop: SavedLoop) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("Share", isDirectory: true)
            .appendingPathComponent(loop.id.uuidString, isDirectory: true)
    }

    // MARK: Patterns

    /// Keep `pattern` as a new record.
    func save(_ pattern: PlayPattern) throws -> SavedPattern {
        do {
            let saved = try SavedPattern(pattern: pattern)
            context.insert(saved)
            do {
                try context.save()
            } catch {
                context.delete(saved)
                throw error
            }
            return saved
        } catch {
            Log.library.error("Saving a pattern failed: \(error, privacy: .public)")
            throw error
        }
    }

    func pattern(of saved: SavedPattern) throws -> PlayPattern {
        do {
            return try PlayPattern.decoded(from: saved.data)
        } catch {
            Log.library.error("Saved pattern \(saved.id, privacy: .public) did not read: \(error, privacy: .public)")
            throw error
        }
    }

    func delete(_ saved: SavedPattern) {
        context.delete(saved)
        do {
            try context.save()
        } catch {
            Log.library.error("Deleting saved pattern \(saved.id, privacy: .public) failed: \(error, privacy: .public)")
        }
    }

    /// The saved loop with this id, if it is still there.
    func savedLoop(_ id: UUID) -> SavedLoop? {
        var fetch = FetchDescriptor<SavedLoop>(predicate: #Predicate { $0.id == id })
        fetch.fetchLimit = 1
        return try? context.fetch(fetch).first
    }

    /// The saved pattern with this id, if it is still there.
    func savedPattern(_ id: UUID) -> SavedPattern? {
        var fetch = FetchDescriptor<SavedPattern>(predicate: #Predicate { $0.id == id })
        fetch.fetchLimit = 1
        return try? context.fetch(fetch).first
    }

    /// The file the play mode's pattern is kept in between launches. None with an in-memory
    /// store, so UI tests always start with an empty pattern and leave nothing behind.
    private var workingURL: URL? {
        inMemory ? nil : folder.appendingPathComponent("working-pattern.json")
    }

    /// The pattern the play mode last held, or nil when there is none or it no longer reads.
    func loadWorking() -> WorkingPattern? {
        guard let workingURL, let data = try? Data(contentsOf: workingURL) else { return nil }
        do {
            var working = try JSONDecoder().decode(WorkingPattern.self, from: data)
            guard working.pattern.version <= PlayPattern.currentVersion else { return nil }
            working.pattern = working.pattern.validated()
            return working
        } catch {
            Log.library.error("The working pattern did not read: \(error, privacy: .public)")
            return nil
        }
    }

    func saveWorking(_ working: WorkingPattern) {
        guard let workingURL else { return }
        do {
            try JSONEncoder().encode(working).write(to: workingURL, options: .atomic)
        } catch {
            Log.library.error("The working pattern did not save: \(error, privacy: .public)")
        }
    }

    /// Save changes made to records since the last save. Logged as well as thrown.
    func commit() throws {
        do {
            try context.save()
        } catch {
            Log.library.error("Saving changes to the store failed: \(error, privacy: .public)")
            throw error
        }
    }
}

