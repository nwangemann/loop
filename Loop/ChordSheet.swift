import LoopCore
import SwiftUI

/// What one chord of the loop is doing: its numeral in the key and, for a chord from outside the
/// key, soundscape's explanation and teaching card. The loop keeps playing behind it.
struct ChordSheet: View {
    let analysis: LoopAnalysis
    let index: Int

    var body: some View {
        let chord = analysis.chords?[index]
        let keyName = analysis.keys?.first?.name ?? "the key"
        let numeral = chord.flatMap { analysis.numeral(at: $0.start) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(chord?.name ?? "—")
                        .font(.largeTitle.weight(.bold))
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
                    if let card = explanation.card { cardView(card) }
                } else {
                    Text("\(chord?.name ?? "This chord") belongs to \(keyName).")
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("explanation-title")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("chord-sheet")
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
