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

import { protocol, target, type Config } from "../src/domain/vocal/session";
test("comfortable targets use only the configured support, and replay is policy-specific", () => {
  const config: Config = {
    kind: "matching",
    minHz: 110,
    maxHz: 440,
    source: "random",
    targets: [],
    feedback: "unassisted",
    holdMs: 500,
    tolerance: 50,
  };
  expect(target(config, () => 0.5)).toBeCloseTo(220);
  expect(target({ ...config, source: "set", targets: [120, 235, 310] }, () => 0.9999)).toBe(310);
  expect(target({ ...config, source: "anchor", targets: [180] }, () => 0.3)).toBe(180);
  expect(protocol(config).replay).toBe("none");
  expect(protocol({ ...config, feedback: "guided" }).replay).toBe("restart-once");
  expect(() => protocol({ ...config, source: "set", targets: [121, 500] })).toThrow();
});
test("unstable and interrupted pitch contributes error but cannot fake a continuous hold", () => {
  const changing = match(
    signal((i) => (i % 2 ? 40 : -40)),
    220,
    50,
    500,
  );
  expect(changing.initialCents).toBeNull();
  expect(changing.maeCents).toBeCloseTo(40);
  expect(changing.outcome).toBe("failure");
  const sparse = match(
    signal((i) => (i < 20 ? 0 : null)),
    220,
    50,
    500,
  );
  expect(sparse.qualifiedMs).toBe(500);
  expect(sparse.outcome).toBe("unmeasurable");
  expect(sparse.corrected).toBe(false);
});

test("matching includes a 45-cent peak-to-peak spread in a stable hold", () => {
  for (const spread of [44.999, 45, 45.001]) {
    const points = Array.from(
      { length: 125 },
      (_, i): Point => [i * 40, transpose(440, i % 2 ? spread / 2 : -spread / 2)],
    );
    const result = match(points, 440, 25, 1000);
    const stable = spread <= 45;
    expect(result.inTuneFraction).toBe(1);
    expect(result.longestMs).toBe(stable ? 5000 : 40);
    expect(result.qualifiedMs).toBe(stable ? 1000 : null);
    expect(result.outcome).toBe(stable ? "success" : "failure");
  }
});
