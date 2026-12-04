// Entry point of the bundle built by scripts/build-core.sh; @SOUNDSCAPE@ is replaced with the path
// of the soundscape checkout.
import { analyzeLoopFeatures, type LoopOptions } from '@SOUNDSCAPE@/src/core/loop.ts';
import type { ChordEstimate } from '@SOUNDSCAPE@/src/core/analysis.ts';
import { cardFor, exampleChords } from '@SOUNDSCAPE@/src/core/cards.ts';
import { CHORD_INTERVALS, type ChordQuality } from '@SOUNDSCAPE@/src/core/chord.ts';
import { isLowConfidence } from '@SOUNDSCAPE@/src/core/confidence.ts';
import {
  correctChord,
  correctKey,
  reharmonize,
  suggestKey,
  type KeyChoice,
} from '@SOUNDSCAPE@/src/core/correction.ts';
import { MODES, type Mode } from '@SOUNDSCAPE@/src/core/mode.ts';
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

/** One chord the player set: the chord whose span holds `time` becomes it (null root: no chord). */
interface ChordFix {
  readonly time: number;
  readonly root: number | null;
  readonly quality: ChordQuality | null;
}

/** What the player has corrected, applied after the analysis on every run. */
interface Corrections {
  readonly key?: KeyChoice;
  readonly chords?: readonly ChordFix[];
}

/**
 * Analyse a loop from features computed by the host, and add what the host shows but must not
 * work out itself: chord and key names spelled with flats or sharps as the key asks, whether the
 * key is uncertain and which key rivals it, and the explanations with their teaching cards.
 */
export function analyze(
  features: FlatFeatures,
  options: LoopOptions & { readonly corrections?: Corrections } = {},
): string {
  const { corrections, ...loopOptions } = options;
  const frames = Array.from({ length: Math.floor(features.chroma.length / 12) }, (_, i) =>
    features.chroma.subarray(12 * i, 12 * i + 12),
  );
  const detected = analyzeLoopFeatures(
    {
      length: features.length,
      chroma: { frames, hop: features.chromaHop, offset: 0 },
      onsets: { values: features.onsets, hop: features.onsetHop },
    },
    loopOptions,
  );
  const analysis = corrections ? applyCorrections(detected, corrections) : detected;
  const key = analysis.keys?.[0];
  const flats = usesFlats(key && { tonic: key.tonic, tonality: tonalityOf(key.mode) });
  // Once the player has set two chords, a neighbour key they fit better, if there is one.
  const suggestion = suggestKey(analysis);
  return JSON.stringify({
    ...analysis,
    keySuggestion: suggestion && {
      tonic: suggestion.tonic,
      mode: suggestion.mode,
      name: keyLabel(suggestion.tonic, suggestion.mode),
    },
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

/** The analysis with the player's chords and key, numerals and cadences counted from them. */
function applyCorrections<A extends Parameters<typeof reharmonize>[0]>(analysis: A, corrections: Corrections): A {
  let chords: ChordEstimate[] = [...(analysis.chords ?? [])];
  for (const fix of corrections.chords ?? []) {
    const index = chords.findIndex((c) => c.start <= fix.time && fix.time < c.end);
    if (index < 0) continue;
    const chord = fix.root === null || fix.quality === null ? null : { root: fix.root, quality: fix.quality };
    chords = correctChord(chords, index, chord);
  }
  const keyed = corrections.key
    ? { ...analysis, keys: correctKey(analysis.keys ?? [], 0, corrections.key) }
    : analysis;
  return { ...keyed, ...reharmonize(keyed, chords) };
}

/** Every key the player can choose, major and minor, named as the analysis names keys. */
export function keyNames(): string {
  const modes = MODES.filter((m) => m === 'major' || m === 'minor');
  return JSON.stringify(
    modes.flatMap((mode) =>
      Array.from({ length: 12 }, (_, tonic) => ({ tonic, mode, name: keyLabel(tonic, mode) })),
    ),
  );
}

/**
 * Every chord the player can set, each root with each quality soundscape knows, named as the
 * analysis names chords in the key `tonic` `mode`.
 */
export function chordNames(tonic: number, mode: Mode): string {
  const flats = usesFlats({ tonic, tonality: tonalityOf(mode) });
  const qualities = Object.keys(CHORD_INTERVALS) as ChordQuality[];
  return JSON.stringify(
    Array.from({ length: 12 }, (_, root) =>
      qualities.map((quality) => ({ root, quality, name: chordName({ root, quality }, flats) })),
    ).flat(),
  );
}
