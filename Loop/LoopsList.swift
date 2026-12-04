import SwiftData
import SwiftUI

/// The saved loops, newest first. A tap plays one; a swipe deletes it with its audio; the share
/// button sends its WAV and labels through the system's share sheet.
struct LoopsList: View {
    let model: RecorderModel
    @Query(sort: \SavedLoop.created, order: .reverse) private var loops: [SavedLoop]
    @Environment(\.dismiss) private var dismiss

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
    }

    private func row(_ loop: SavedLoop) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(loop.keyName ?? "—").font(.headline)
                Spacer()
                Text(loop.tempo.map { "\(Int($0.rounded())) BPM" } ?? "—")
                    .font(.subheadline.monospacedDigit())
            }
            Text(loop.chordNames.joined(separator: "  "))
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
