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

    /// Remove the record and its audio.
    func delete(_ loop: SavedLoop) {
        try? FileManager.default.removeItem(at: url(of: loop))
        context.delete(loop)
        try? context.save()
    }

    func commit() {
        try? context.save()
    }
}
