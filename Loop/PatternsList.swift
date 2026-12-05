import LoopCore
import SwiftData
import SwiftUI

/// The saved patterns, newest first. A tap puts one on the pads; a swipe to the left deletes
/// it; a swipe to the right, or a long press, renames it. New starts an empty pattern.
struct PatternsList: View {
    let model: PlayModel
    @Query(sort: \SavedPattern.created, order: .reverse) private var patterns: [SavedPattern]
    @Environment(\.dismiss) private var dismiss
    /// The pattern being renamed, and the name as typed so far.
    @State private var renaming: SavedPattern?
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            Group {
                if patterns.isEmpty {
                    ContentUnavailableView(
                        "No saved patterns", systemImage: "square.grid.2x2",
                        description: Text("Save a pattern to find it here."))
                } else {
                    List {
                        ForEach(Array(patterns.enumerated()), id: \.element.id) { index, pattern in
                            Button {
                                model.open(pattern)
                                dismiss()
                            } label: {
                                row(pattern)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pattern-row-\(index)")
                            .swipeActions(edge: .leading) {
                                renameButton(pattern, index: index).tint(.accentColor)
                            }
                            .contextMenu { renameButton(pattern, index: index) }
                        }
                        .onDelete { offsets in
                            for index in offsets { model.delete(patterns[index]) }
                        }
                    }
                }
            }
            .navigationTitle("Patterns")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("New") {
                        model.startNew()
                        dismiss()
                    }
                    .accessibilityIdentifier("new-pattern")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("patterns-done")
                }
            }
        }
        .accessibilityIdentifier("patterns-list")
        .alert("Rename pattern", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draft, prompt: Text("Name"))
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let renaming { model.rename(renaming, to: draft) }
                renaming = nil
            }
        } message: {
            Text("Leave it empty to name the pattern by its meter and tempo.")
        }
    }

    private func renameButton(_ pattern: SavedPattern, index: Int) -> some View {
        Button {
            draft = pattern.name ?? ""
            renaming = pattern
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        .accessibilityIdentifier("rename-pattern-\(index)")
    }

    private func row(_ pattern: SavedPattern) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(pattern.title).font(.headline)
                    .accessibilityIdentifier("pattern-title")
                Spacer()
                Text(pattern.bars == 1 ? "1 bar" : "\(pattern.bars) bars")
                    .font(.subheadline.monospacedDigit())
            }
            // A named pattern keeps its meter and tempo in view, ahead of its layers.
            Text(
                ([pattern.name == nil ? nil : LoopName.patternTitle(name: nil, meter: pattern.meter, tempo: pattern.tempo)]
                    .compactMap(\.self) + [pattern.layers.joined(separator: "  ")]).joined(separator: " · ")
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Text(pattern.created, format: .dateTime.day().month().hour().minute())
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
