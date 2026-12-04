// Write the fixtures the Swift parity tests read: a short loop as raw 32-bit floats, and what
// soundscape's own code computes from it (downsampled audio, chromagram, onset envelope, analysis).
// Usage: node scripts/make-fixtures.ts <soundscape checkout> <output folder>
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [soundscape = '', out = ''] = process.argv.slice(2);
const core = (file: string) => import(join(soundscape, 'src/core', file));
const { downsample } = await core('dsp.ts');
const { analyzeLoop, loopFeatures, LOOP_COPIES } = await core('loop.ts');

const RATE = 44100;
const BPM = 120;
/** C – G – Am – F, a bar each, struck on every beat, with a little seeded noise. */
const bars: [number, boolean][] = [
  [0, false],
  [7, false],
  [9, true],
  [5, false],
];
const beat = (60 / BPM) * RATE;
const samples = new Float32Array(bars.length * 4 * beat);
let seed = 12345;
for (let i = 0; i < samples.length; i++) {
  const [root, minor] = bars[Math.floor(i / (4 * beat))] ?? [0, false];
  const t = (i % beat) / RATE;
  let v = 0;
  for (const midi of [48 + root, 60 + root + (minor ? 3 : 4), 60 + root + 7])
    v += Math.sin(2 * Math.PI * 440 * 2 ** ((midi - 69) / 12) * t);
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
  samples[i] = (v / 3) * Math.exp(-4 * t) + 0.01 * (seed / 4294967296 - 0.5);
}
const audio = { samples, sampleRate: RATE };
writeFileSync(join(out, 'loop-44100.f32'), new Uint8Array(samples.buffer));

const low = downsample(audio);
const features = loopFeatures(audio);
const round = (values: ArrayLike<number>) => Array.from(values, (v) => Number(v.toPrecision(9)));
writeFileSync(
  join(out, 'expected.json'),
  JSON.stringify({
    sampleRate: RATE,
    copies: LOOP_COPIES,
    downsampled: { sampleRate: low.sampleRate, length: low.samples.length, head: round(low.samples.subarray(0, 2000)) },
    chroma: { hop: features.chroma.hop, frames: features.chroma.frames.map(round) },
    onsets: { hop: features.onsets.hop, values: round(features.onsets.values) },
    analysis: analyzeLoop(audio),
  }),
);
console.log(`Wrote fixtures to ${out}`);
