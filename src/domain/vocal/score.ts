import { cents, transpose } from "../music";
import { detector, type Frame } from "../../audio/yin";

export const motions = ["up", "down", "arch", "dip", "steady"] as const;
export type Motion = (typeof motions)[number];
export const rules = {
  responseMs: 5000,
  gapMs: 60,
  minCoverage: 0.4,
  stableMs: 240,
  maxSpreadCents: 45,
  changeCents: 80,
  consistency: 0.65,
  steadySdCents: 35,
  bins: 10,
} as const;
export type Point = [ms: number, hz: number | null];
export function point(frame: Frame): Point {
  const { ms, hz, voiced, rms, confidence } = frame;
  return [
    ms,
    voiced &&
    rms >= detector.minRms &&
    confidence >= detector.minConfidence &&
    hz !== null &&
    hz >= detector.minHz &&
    hz <= detector.maxHz
      ? hz
      : null,
  ];
}
type Sample = { at: number; w: number; x: number };
function sum(a: Sample[], f: (x: number) => number = () => 1) {
  return a.reduce((s, v) => s + v.w * f(v.x), 0);
}
function median(a: Sample[]) {
  let half = sum(a) / 2;
  for (const s of [...a].sort((u, v) => u.x - v.x)) {
    half -= s.w;
    if (half <= 0) return s.x;
  }
  return null;
}
function deviation(a: Sample[]) {
  const n = sum(a);
  if (!n) return null;
  const mean = sum(a, (x) => x) / n;
  return Math.sqrt(sum(a, (x) => (x - mean) ** 2) / n);
}
function samples(points: Point[], ref: number) {
  return points.flatMap(([at, hz], i) => {
    const next = points[i + 1]?.[0] ?? rules.responseMs;
    const w = Math.min(next - at, next - at > rules.gapMs ? detector.hopMs : rules.gapMs);
    return hz === null || w <= 0 ? [] : [{ at, w, x: cents(hz, ref) }];
  });
}
function common(a: Sample[]) {
  const validMs = sum(a);
  return { frames: a.length, validMs, coverage: validMs / rules.responseMs, sdCents: deviation(a) };
}
export function match(
  points: Point[],
  target: number,
  tolerance: number,
  holdMs: number,
  spreadRule: "inclusive" | "legacy" = "inclusive",
) {
  // Hz-to-cents roundoff can put an exact 45-cent spread just above the limit.
  const spreadLimit = rules.maxSpreadCents + (spreadRule === "legacy" ? 0 : 1e-12);
  const a = samples(points, target),
    stats = common(a);
  const inside = (x: number) => Math.abs(x) <= tolerance + 1e-8;
  let initial: number | null = null,
    final: number | null = null,
    entryMs: number | null = null,
    qualifiedMs: number | null = null,
    longestMs = 0;
  const onset = a[0]?.at;
  // Scan contiguous subwindows. At most 125 frames in a response.
  for (let i = 0; i < a.length; i++) {
    let lo = Infinity,
      hi = -Infinity,
      all = true;
    const window: Sample[] = [];
    if (entryMs === null && inside(a[i].x)) entryMs = a[i].at - onset;
    for (let j = i; j < a.length; j++) {
      const s = a[j];
      if (j > i && s.at > a[j - 1].at + a[j - 1].w + 1e-6) break;
      lo = Math.min(lo, s.x);
      hi = Math.max(hi, s.x);
      if (hi - lo > spreadLimit) break;
      window.push(s);
      all = all && inside(s.x);
      const length = s.at + s.w - a[i].at;
      if (length >= rules.stableMs && length - s.w < rules.stableMs) {
        const center = median(window);
        initial ??= center;
        final = center;
      }
      if (all) {
        longestMs = Math.max(longestMs, length);
        if (length >= holdMs) qualifiedMs ??= a[i].at - onset + holdMs;
      }
    }
  }
  const n = stats.validMs;
  const outcome =
    stats.coverage < rules.minCoverage
      ? "unmeasurable"
      : qualifiedMs !== null
        ? "success"
        : "failure";
  const delta = initial !== null && final !== null ? final - initial : null;
  return {
    ...stats,
    outcome,
    initialCents: initial,
    finalCents: final,
    initialAbsCents: initial === null ? null : Math.abs(initial),
    finalAbsCents: final === null ? null : Math.abs(final),
    maeCents: n ? sum(a, Math.abs) / n : null,
    medianAbsCents: median(a.map((s) => ({ ...s, x: Math.abs(s.x) }))),
    rmseCents: n ? Math.sqrt(sum(a, (x) => x * x) / n) : null,
    inTuneFraction: n ? sum(a, (x) => Number(inside(x))) / n : null,
    longestMs,
    entryMs,
    qualifiedMs,
    reductionCents: initial === null || final === null ? null : Math.abs(initial) - Math.abs(final),
    correction: delta === null ? null : delta > 0 ? "up" : delta < 0 ? "down" : "steady",
    corrected:
      outcome === "success" &&
      initial !== null &&
      !inside(initial) &&
      final !== null &&
      inside(final) &&
      qualifiedMs !== null &&
      qualifiedMs >= rules.stableMs,
  };
}

export function glide(points: Point[], motion: Motion) {
  const a = samples(points, 440),
    stats = common(a);
  const width = rules.responseMs / rules.bins;
  const bins = Array.from({ length: rules.bins }, (_, i) => {
    const part = a
      .map((s) => ({
        ...s,
        w: Math.max(0, Math.min(s.at + s.w, (i + 1) * width) - Math.max(s.at, i * width)),
      }))
      .filter((s) => s.w);
    return sum(part) >= width * 0.3 ? median(part) : null;
  });
  const start = bins[0] ?? bins[1],
    end = bins[9] ?? bins[8];
  const middle = bins.slice(4, 6).filter((x) => x !== null);
  const turn = motion === "arch" || motion === "dip";
  const pivot = middle.length ? middle.reduce((a, b) => a + b) / middle.length : null;
  const changeCents = start === null || end === null ? null : end - start;
  const first = motion === "up" || motion === "arch" ? 1 : -1;
  const pairs = bins.flatMap((x, i) => {
    const prev = bins[i - 1];
    if (x == null || prev == null || (turn && i === 5)) return [];
    return [
      motion === "steady"
        ? Math.abs(x - prev) <= rules.steadySdCents
        : (x - prev) * first * (turn && i > 5 ? -1 : 1) >= -10,
    ];
  });
  const consistency = pairs.length ? pairs.filter(Boolean).length / pairs.length : null;
  const valid =
    stats.coverage >= rules.minCoverage &&
    start !== null &&
    end !== null &&
    pairs.length >= 4 &&
    (!turn || pivot !== null);
  const directionCorrect = !valid
    ? null
    : motion === "steady"
      ? (stats.sdCents ?? Infinity) <= rules.steadySdCents
      : turn
        ? pivot !== null &&
          Math.min((pivot - start) * first, (pivot - end) * first) >= rules.changeCents
        : (end - start) * first >= rules.changeCents;
  return {
    ...stats,
    startHz: start === null ? null : transpose(440, start),
    changeCents,
    turnCents: turn && pivot !== null && start !== null ? pivot - start : null,
    consistency,
    directionCorrect,
    outcome: !valid
      ? "unmeasurable"
      : directionCorrect && (consistency ?? 0) >= rules.consistency
        ? "success"
        : "failure",
  };
}
