import SwiftData
import SwiftUI

/// The saved loops, newest first. A tap plays one; a swipe to the left deletes it with its audio;
/// a swipe to the right, or a long press, renames it; the share button sends its WAV and labels
/// through the system's share sheet.
struct LoopsList: View {
    let model: RecorderModel
    @Query(sort: \SavedLoop.created, order: .reverse) private var loops: [SavedLoop]
    @Environment(\.dismiss) private var dismiss
    /// The loop being renamed, and the name as typed so far.
    @State private var renaming: SavedLoop?
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            Group {
                if loops.isEmpty {
                    ContentUnavailableView(
                        "No saved loops", systemImage: "waveform",
                        description: Text("Save a loop while it plays to find it here."))
                } else {
                    List {
                        ForEach(Array(loops.enumerated()), id: \.element.id) { index, loop in
                            HStack {
                                Button {
                                    model.open(loop)
                                    dismiss()
                                } label: {
                                    row(loop)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("loop-row-\(index)")
                                if let library = model.library {
                                    ShareLink(items: library.shareFiles(for: loop)) { file in
                                        SharePreview(file.lastPathComponent)
                                    } label: {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                    }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .accessibilityIdentifier("share-loop-\(index)")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                renameButton(loop, index: index).tint(.accentColor)
                            }
                            .contextMenu { renameButton(loop, index: index) }
                        }
                        .onDelete { offsets in
                            for index in offsets { model.delete(loops[index]) }
                        }
                    }
                }
            }
            .navigationTitle("Loops")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("loops-done")
                }
            }
        }
        .accessibilityIdentifier("loops-list")
        .alert("Rename loop", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draft, prompt: Text(renaming?.keyName ?? "Name"))
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let renaming { model.rename(renaming, to: draft) }
                renaming = nil
            }
        } message: {
            Text("Leave it empty to name the loop by its key.")
        }
    }

    private func renameButton(_ loop: SavedLoop, index: Int) -> some View {
        Button {
            draft = loop.name ?? ""
            renaming = loop
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        .accessibilityIdentifier("rename-loop-\(index)")
    }

    private func row(_ loop: SavedLoop) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(loop.title).font(.headline)
                    .accessibilityIdentifier("loop-title")
                Spacer()
                Text(loop.tempo.map { "\(Int($0.rounded())) BPM" } ?? "—")
                    .font(.subheadline.monospacedDigit())
            }
            // A named loop keeps its key in view, ahead of the chords.
            Text(([loop.name == nil ? nil : loop.keyName].compactMap(\.self) + [loop.chordNames.joined(separator: "  ")]).joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(loop.created, format: .dateTime.day().month().hour().minute())
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
