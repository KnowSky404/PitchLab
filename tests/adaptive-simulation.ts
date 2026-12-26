// Offline experiment only. These tracks do not estimate anything in the exercise.
import { differences } from "../src/domain/training/comparison";
import { step, advance, initial, suggestion } from "../src/domain/training/adaptive";
import { wilson } from "../src/domain/training/evidence";

export const pairs = 4096;
type Observer = (gap: number, answer: number) => number;
function probability(x: number, target: number) {
  return 0.5 + 0.5 / (1 + Math.SQRT2 * (target / x) ** 2);
}
type Scenario = { label: string; seed: number; observer: Observer; target?: number };
export const scenarios: Scenario[] = [
  { label: "guess", seed: 8701, observer: () => 0.5 },
  { label: "perfect", seed: 8702, observer: () => 1 },
  { label: "lapse", seed: 8703, observer: (x) => 0.9 * probability(x, 100) + 0.05 },
  { label: "drift", seed: 8704, observer: (x, i) => probability(x, i <= 12 ? 25 : 400) },
  ...[25, 100, 400].map((target, i) => ({
    label: String(target),
    target,
    seed: 8705 + i,
    observer: (x: number) => probability(x, target),
  })),
  { label: "wrong", seed: 8708, observer: () => 0 },
];

function mulberry32(seed: number) {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let x = seed;
    x = Math.imul(x ^ (x >>> 15), x | 1);
    x ^= x + Math.imul(x ^ (x >>> 7), x | 61);
    return ((x ^ (x >>> 14)) >>> 0) / 2 ** 32;
  };
}
export function track(index: 8 | 12, respond: (x: number, i: number) => boolean) {
  let position = { index: index as number, streak: false, blocks: 0 };
  let lastMove = 0;
  const reversals: number[] = [];
  for (let i = 1; i <= 60; i++) {
    const before = position.index;
    position = step(position, respond(6.25 * 2 ** (before / 2), i), 14);
    const move = position.index - before;
    if (move) {
      if (lastMove && move !== lastMove) reversals.push(before);
      lastMove = move;
    }
    if (position.blocks === 3) return { reason: "boundary" as const, i, reversals };
    if (reversals.length === 10)
      return {
        reason: "complete" as const,
        i,
        reversals,
        sum: reversals.slice(-6).reduce((a, b) => a + b, 0),
      };
  }
  return { reason: "cap" as const, i: 60, reversals };
}
export function supported(correct: number) {
  const ci = wilson(correct, 40);
  return !!ci && ci.low > 0.5 && ci.low <= Math.SQRT1_2 && ci.high >= Math.SQRT1_2;
}
export function agree(first: number, second: number) {
  return Math.abs(first - second) <= 12;
}
function quantile(sorted: number[], p: number) {
  const k = (sorted.length - 1) * p;
  const lo = Math.floor(k);
  return sorted[lo] + (sorted[Math.ceil(k)] - sorted[lo]) * (k - lo);
}
export function simulate({ seed, label, observer, target }: Scenario) {
  const random = mulberry32(seed);
  const respond = (x: number, i: number) => random() < observer(x, i);
  let complete = 0,
    boundary = 0,
    cap = 0,
    mixed = 0,
    attempted = 0,
    confirmed = 0;
  const errors: number[] = [];
  for (let n = 0; n < pairs; n++) {
    const first = track(8, respond);
    const second = track(12, respond);
    const blocked = first.reason === "boundary" || second.reason === "boundary";
    const capped = first.reason === "cap" || second.reason === "cap";
    if (blocked) boundary++;
    if (capped) cap++;
    if (blocked && capped) mixed++;
    if (first.reason !== "complete" || second.reason !== "complete") continue;
    complete++;
    // Each track log2 mean is baseline + sum/(2*6). Average both before filtering.
    const midpoint = 6.25 * 2 ** ((first.sum + second.sum) / 24);
    if (target) errors.push(Math.log2(midpoint / target));
    if (!agree(first.sum, second.sum)) continue;
    attempted++;
    let correct = 0;
    // Sign-independent models. Trial 61 uses the late state for the drift case.
    for (let j = 0; j < 40; j++) if (respond(midpoint, 61)) correct++;
    if (supported(correct)) confirmed++;
  }
  errors.sort((a, b) => a - b);
  const rate = (a: number, b: number) => (b ? a / b : null);
  return {
    label,
    seed,
    pairs,
    complete,
    completion: rate(complete, pairs),
    boundary,
    boundaryRate: rate(boundary, pairs),
    cap,
    mixed,
    discordant: complete - attempted,
    attempted,
    confirmed,
    yield: rate(confirmed, pairs),
    conditional: rate(confirmed, attempted),
    bias: errors.length ? errors.reduce((a, b) => a + b, 0) / errors.length : null,
    medianAbsolute: errors.length
      ? quantile(
          errors.map(Math.abs).sort((a, b) => a - b),
          0.5,
        )
      : null,
    p05: errors.length ? quantile(errors, 0.05) : null,
    p95: errors.length ? quantile(errors, 0.95) : null,
  };
}
// Separate descriptive check of the shorter, shipped exercise. No estimate or gate.
export function simulatePractice({ label, seed, observer }: Scenario) {
  const random = mulberry32(seed + 1000);
  const histogram = differences.map(() => 0);
  let boundary = 0;
  for (let run = 0; run < pairs; run++) {
    let state = initial;
    while (!state.stop) {
      state = advance(state, random() < observer(differences[state.index], state.count + 1));
    }
    const next = suggestion(state);
    if (next === null) boundary++;
    else histogram[differences.indexOf(next)]++;
  }
  return { label, seed: seed + 1000, boundary, suggested: pairs - boundary, histogram };
}
if (import.meta.main) {
  const result = process.argv.includes("--practice")
    ? scenarios.map(simulatePractice)
    : scenarios.map(simulate);
  console.log(JSON.stringify(result, null, 2));
}
