import LoopCore
import SwiftUI

/// What one chord of the loop is doing: its numeral in the key and, for a chord from outside the
/// key, soundscape's explanation and teaching card; and a way to set the chord when the analysis
/// heard it wrong. The loop keeps playing behind it.
struct ChordSheet: View {
    let model: RecorderModel
    let analysis: LoopAnalysis
    let index: Int

    /// The qualities offered first; the rest are under "More".
    private static let mainQualities = ["maj", "min", "7"]
    private static let otherQualities = ["maj7", "min7", "sus2", "sus4", "dim", "aug", "dim7", "hdim7"]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chord = analysis.chords?[index]
        let keyName = analysis.keys?.first?.name ?? "the key"
        let numeral = chord.flatMap { analysis.numeral(at: $0.start) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(chord?.name ?? "—")
                            .font(.largeTitle.weight(.bold))
                        Spacer()
                        Button("Done") { dismiss() }
                            .fontWeight(.semibold)
                            .accessibilityIdentifier("chord-sheet-done")
                    }
                    if let numeral {
                        Text("\(numeral) in \(keyName)")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
                if let explanation = analysis.explanation(forChord: index) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(explanation.title)
                            .font(.title3.weight(.semibold))
                            .accessibilityIdentifier("explanation-title")
                        Text(explanation.text)
                    }
                } else if chord?.chord == nil {
                    Text("No chord here.")
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("explanation-title")
                } else {
                    Text("\(chord?.name ?? "This chord") belongs to \(keyName).")
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("explanation-title")
                }
                // The picker comes before the card: whoever opens the sheet to fix the chord should
                // not have to scroll past the lesson.
                if let chord { changeChord(chord) }
                if let card = analysis.explanation(forChord: index)?.card { cardView(card) }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("chord-sheet")
    }

    /// Root and quality buttons that set the chord, named for the key by the analysis script.
    private func changeChord(_ chord: LoopAnalysis.Chord) -> some View {
        let current = chord.chord
        let root = current?.root ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Change chord").font(.headline)
                Spacer()
                if chord.userSet == true {
                    Text("Set by you")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("chord-note")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(0..<12, id: \.self) { candidate in
                    let name = model.chordName(root: candidate, quality: "maj") ?? "?"
                    choice(name, selected: current?.root == candidate) {
                        model.setChord(index, to: .init(root: candidate, quality: current?.quality ?? "maj"))
                    }
                    .accessibilityIdentifier("root-\(candidate)")
                }
            }
            HStack(spacing: 6) {
                ForEach(Self.mainQualities, id: \.self) { quality in
                    choice(model.chordName(root: root, quality: quality) ?? quality, selected: current?.quality == quality) {
                        model.setChord(index, to: .init(root: root, quality: quality))
                    }
                    .accessibilityIdentifier("quality-\(quality)")
                }
                Menu {
                    ForEach(Self.otherQualities, id: \.self) { quality in
                        Button(model.chordName(root: root, quality: quality) ?? quality) {
                            model.setChord(index, to: .init(root: root, quality: quality))
                        }
                        .accessibilityIdentifier("quality-\(quality)")
                    }
                } label: {
                    Text(current.map { Self.otherQualities.contains($0.quality) } == true ? chord.name : "More")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("quality-more")
            }
            HStack {
                Button("No chord") { model.setChord(index, to: nil) }
                    .accessibilityIdentifier("no-chord")
                Spacer()
                if chord.userSet == true {
                    Button("Use detected chord") { model.resetChord(index) }
                        .accessibilityIdentifier("chord-reset")
                }
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.small)
        .disabled(model.isAnalysing)
    }

    /// One button of the picker, filled when it is the chord's current root or quality.
    @ViewBuilder private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        if selected {
            Button(action: action) { Text(title).lineLimit(1).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
        } else {
            Button(action: action) { Text(title).lineLimit(1).frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
        }
    }

    private func cardView(_ card: LoopAnalysis.Card) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(card.title)
                .font(.headline)
                .accessibilityIdentifier("card-title")
            ForEach(Array(card.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
            }
            HStack(spacing: 6) {
                ForEach(Array(card.example.enumerated()), id: \.offset) { _, chord in
                    VStack(spacing: 2) {
                        Text(chord.name).font(.subheadline.weight(.semibold))
                        Text(chord.numeral).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityIdentifier("card-example")
            Text(card.caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }
}
