import { expect, test } from "bun:test";
import vectors from "../shared/test-vectors/vocal-control-v1.json";
import { transpose } from "../src/domain/music";
import { glide, type Motion, type Point } from "../src/domain/vocal/score";

test("Web vocal-control v1 produces the shared Apple reference metrics", () => {
  expect(vectors.version).toBe(1);
  for (const input of vectors.cases) {
    const points: Point[] = [];
    const skipped = new Set<number>(input.skip);
    for (let i = 0; i * input.hopMs < 5000; i++) {
      if (skipped.has(i)) continue;
      const ms = i * input.hopMs;
      const cents = input.centsByBin[Math.floor(ms / 500)];
      points.push([ms, cents === null ? null : transpose(vectors.referenceHz, cents)]);
    }
    const actual = glide(points, input.motion as Motion);
    expect(Object.keys(actual).sort(), input.name).toEqual(Object.keys(input.expected).sort());
    for (const [field, value] of Object.entries(actual)) {
      const expected = input.expected[field as keyof typeof input.expected];
      if (typeof value === "number" && typeof expected === "number") {
        expect(Math.abs(value - expected), `${input.name}: ${field}`).toBeLessThanOrEqual(
          vectors.absoluteTolerance,
        );
      } else {
        expect(value, `${input.name}: ${field}`).toEqual(expected);
      }
    }
  }
});
