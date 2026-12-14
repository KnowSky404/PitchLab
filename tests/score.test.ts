import { test, expect } from "bun:test";
import { glide, match, point, type Point } from "../src/domain/vocal/score";
import { transpose } from "../src/domain/music";
export function signal(fn: (i: number) => number | null): Point[] {
  return Array.from({ length: 125 }, (_, i) => {
    const offset = fn(i);
    return [40 * i, offset === null ? null : transpose(220, offset)];
  });
}
test("weighted vocal errors, coverage, gaps and stable correction", () => {
  const r = match(
    signal((i) => (i < 25 ? -120 : 0)),
    220,
    50,
    1000,
  );
  expect(r.initialCents).toBeCloseTo(-120);
  expect(r.finalCents).toBe(0);
  expect(r.reductionCents).toBeCloseTo(120);
  expect(r.correction).toBe("up");
  expect(r.corrected).toBe(true);
  expect(r.entryMs).toBe(1000);
  expect(r.qualifiedMs).toBe(2000);
  expect(r.maeCents).toBeCloseTo(24);
  expect(r.sdCents).toBeCloseTo(48);
  expect(r.rmseCents).toBeCloseTo(Math.sqrt(2880));
  expect(r.medianAbsCents).toBe(0);
  const s = match(
    [
      [0, 220],
      [10, 440],
      [60, null],
    ],
    220,
    25,
    500,
  );
  expect(s.maeCents).toBeCloseTo(1000);
  expect(s.outcome).toBe("unmeasurable");
  expect(match([], 220, 25, 500).maeCents).toBeNull();
  expect(
    match(
      signal((i) => (i % 10 ? 10 : null)),
      220,
      10,
      500,
    ).outcome,
  ).toBe("failure");
  expect(
    match(
      signal(() => 10),
      220,
      10,
      500,
    ).outcome,
  ).toBe("success");
  expect(
    match(
      signal(() => 1200),
      220,
      100,
      500,
    ).outcome,
  ).toBe("failure");
  expect(point({ ms: 0, hz: 220, confidence: 0.7, voiced: true, rms: 0.1 })).toEqual([0, null]);
});
test("glide bins resist outliers and reject sparse input", () => {
  for (const motion of ["up", "down", "arch", "dip", "steady"] as const) {
    const g = glide(
      signal((i) =>
        i === 0 || i === 124
          ? 1000
          : {
              up: i * 2,
              down: -2 * i,
              arch: -4 * Math.abs(i - 62),
              dip: 4 * Math.abs(i - 62),
              steady: 0,
            }[motion],
      ),
      motion,
    );
    if (motion === "steady") expect(g.outcome).toBe("failure");
    else expect(g.outcome).toBe("success");
  }
  expect(
    glide(
      signal(() => 0),
      "steady",
    ).outcome,
  ).toBe("success");
  expect(
    glide(
      signal((i) => -2 * i),
      "up",
    ).outcome,
  ).toBe("failure");
  expect(
    glide(
      signal((i) => (i < 10 ? 1 : null)),
      "up",
    ).outcome,
  ).toBe("unmeasurable");
});
