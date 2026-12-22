import { expect, test } from "bun:test";
import vectors from "../shared/test-vectors/vocal-matching-v1.json";
import { transpose } from "../src/domain/music";
import { match, type Point } from "../src/domain/vocal/score";

test("Web vocal-matching v1 produces the shared Apple reference metrics", () => {
  expect(vectors.version).toBe(1);
  for (const input of vectors.cases) {
    const offsets = input.runs.flatMap((r) =>
      Array.from({ length: r.frames }, (_, i) => r.repeat[i % r.repeat.length]),
    );
    const points: Point[] = [];
    const skipped = new Set<number>(input.skip);
    for (let i = 0; i < offsets.length && i * input.hopMs < 5000; i++) {
      if (skipped.has(i)) continue;
      const offset = offsets[i];
      points.push([i * input.hopMs, offset === null ? null : transpose(input.targetHz, offset)]);
    }
    const actual = match(points, input.targetHz, input.tolerance, input.holdMs);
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
