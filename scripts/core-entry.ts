// Entry point of the bundle built by scripts/build-core.sh; @SOUNDSCAPE@ is replaced with the path
// of the soundscape checkout.
import { analyzeLoopFeatures, type LoopOptions } from '@SOUNDSCAPE@/src/core/loop.ts';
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
 * Analyse a loop from features computed by the host, and add the names to show: chords and the
 * key spelled with flats or sharps as the key asks.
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
    keys: analysis.keys?.map((k) => ({ ...k, name: `${noteName(k.tonic, flats)} ${k.mode}` })),
    chords: analysis.chords?.map((c) => ({ ...c, name: chordName(c.chord, flats) })),
  });
}
