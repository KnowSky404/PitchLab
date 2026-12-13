import { z } from "zod";
import { transpose, tuningHz } from "../music";

export const levels = [1200, 700, 400, 200, 100, 50, 25, 10] as const;
export const difficulty = z.literal(levels);
export type Level = z.infer<typeof difficulty>;
export type Mode = "practice" | "assessment";
export type Answer = "higher" | "lower";
export type Random = () => number;
const bounds = { minHz: 110, maxHz: 880 };
export function protocol(mode: Mode, level: Level, range = bounds) {
  const { minHz, maxHz } = range;
  const assessment = mode === "assessment";
  if (
    !levels.includes(level) ||
    !Number.isFinite(maxHz) ||
    minHz <= 0 ||
    !(transpose(minHz, level) < transpose(maxHz, -level))
  )
    throw new RangeError("No shared reference range");
  return {
    protocolId: "pitch-direction",
    protocolVersion: 1,
    mode,
    difficulty: level,
    minHz,
    maxHz,
    tuningHz,
    waveform: "sine",
    durationMs: 400,
    gapMs: 200,
    attackMs: 12,
    releaseMs: 25,
    gainPolicy: "fixed",
    peakGain: 0.16,
    replay: !assessment,
    feedback: assessment ? "final" : "immediate",
    trialCount: assessment ? 20 : 10,
  } as const;
}
export type Protocol = ReturnType<typeof protocol>;
export type Pair = { firstHz: number; secondHz: number; signedCents: number };
export function direction(pair: Pair): Answer {
  return pair.secondHz > pair.firstHz ? "higher" : "lower";
}

export function generate(p: Protocol, random: Random): Pair[] {
  const { trialCount, difficulty, minHz, maxHz } = p;
  const signs: number[] = Array.from({ length: trialCount }, (_, i) =>
    i < trialCount / 2 ? 1 : -1,
  );
  for (let i = signs.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [signs[i], signs[j]] = [signs[j], signs[i]];
  }
  // Draw from the same log-frequency support for either sign.
  const low = transpose(minHz, difficulty);
  const high = transpose(maxHz, -difficulty);
  return signs.map((sign) => {
    const firstHz = low * (high / low) ** random();
    const signedCents = sign * difficulty;
    const secondHz = Math.max(minHz, Math.min(maxHz, transpose(firstHz, signedCents)));
    return { firstHz, secondHz, signedCents };
  });
}
