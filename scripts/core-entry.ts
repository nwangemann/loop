// Entry point of the bundle built by scripts/build-core.sh; @SOUNDSCAPE@ is replaced with the path
// of the soundscape checkout.
import { analyzeLoopFeatures, type LoopOptions } from '@SOUNDSCAPE@/src/core/loop.ts';
import { cardFor, exampleChords } from '@SOUNDSCAPE@/src/core/cards.ts';
import { isLowConfidence } from '@SOUNDSCAPE@/src/core/confidence.ts';
import { explain, keyLabel, rivalKeyNote } from '@SOUNDSCAPE@/src/core/explain.ts';
import { tonalityOf } from '@SOUNDSCAPE@/src/core/harmony.ts';
import { chordName, noteName, usesFlats } from '@SOUNDSCAPE@/src/core/spelling.ts';

interface FlatFeatures {
  readonly length: number;
  /** Chroma frames end to end, 12 values each. */
  readonly chroma: Float64Array;
  readonly chromaHop: number;
  readonly onsets: Float64Array;
  readonly onsetHop: number;
}

/**
 * Analyse a loop from features computed by the host, and add what the host shows but must not
 * work out itself: chord and key names spelled with flats or sharps as the key asks, whether the
 * key is uncertain and which key rivals it, and the explanations with their teaching cards.
 */
export function analyze(features: FlatFeatures, options: LoopOptions = {}): string {
  const frames = Array.from({ length: Math.floor(features.chroma.length / 12) }, (_, i) =>
    features.chroma.subarray(12 * i, 12 * i + 12),
  );
  const analysis = analyzeLoopFeatures(
    {
      length: features.length,
      chroma: { frames, hop: features.chromaHop, offset: 0 },
      onsets: { values: features.onsets, hop: features.onsetHop },
    },
    options,
  );
  const key = analysis.keys?.[0];
  const flats = usesFlats(key && { tonic: key.tonic, tonality: tonalityOf(key.mode) });
  return JSON.stringify({
    ...analysis,
    keys: analysis.keys?.map((k) => ({
      ...k,
      name: `${noteName(k.tonic, flats)} ${k.mode}`,
      lowConfidence: isLowConfidence(k.confidence),
      rival: k.rival && {
        ...k.rival,
        name: keyLabel(k.rival.tonic, k.rival.mode),
        // "A minor (the relative minor, with the same notes)"
        note: rivalKeyNote(k),
      },
    })),
    chords: analysis.chords?.map((c) => ({ ...c, name: chordName(c.chord, flats) })),
    explanations: explain(analysis).map((e) => {
      const card = cardFor(e);
      return {
        id: e.id,
        kind: e.kind,
        title: e.title,
        text: e.text,
        // Indexes into `chords` of every place it applies; for the key, its first chord.
        chords: e.at.flatMap((span) => span.chordIndex ?? []),
        tentative: e.tentative !== undefined,
        card: card && {
          id: card.id,
          title: card.title,
          paragraphs: card.paragraphs,
          caption: card.example.caption,
          example: exampleChords(card.example).map((c) => ({
            numeral: c.numeral,
            name: chordName(
              c.chord,
              usesFlats({ tonic: c.key.tonic, tonality: tonalityOf(c.key.mode) }),
            ),
            beats: c.beats,
          })),
        },
      };
    }),
  });
}
