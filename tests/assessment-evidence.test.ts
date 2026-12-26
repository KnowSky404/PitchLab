import { expect, test } from "bun:test";
import { assessmentEvidence, wilson } from "../src/domain/training/evidence";
import { protocol } from "../src/domain/training/protocol";
import { Training } from "../src/domain/training/session";
import { parseSession } from "../src/storage/schema";

function round(id: string, p = protocol("assessment", 100), volume = 35) {
  return new Training(p, volume, id, () => 0.25, {
    now: () => 1,
    iso: () => new Date(0).toISOString(),
  });
}

function complete(run: Training) {
  while (run.state !== "finished") {
    run.play();
    run.played();
    run.answer("higher");
    run.next();
  }
  return parseSession(run.snapshot());
}

test("Wilson limits handle sparse counts and reject invalid denominators or successes", () => {
  expect(wilson(10, 20)?.low).toBeCloseTo(0.2993, 4);
  expect(wilson(10, 20)?.high).toBeCloseTo(0.7007, 4);
  expect(wilson(0, 20)?.low).toBe(0);
  expect(wilson(20, 20)?.high).toBe(1);
  expect(wilson(0, 20)?.high).toBeCloseTo(0.1611, 4);
  expect(wilson(0, 0)).toBeNull();
  expect(wilson(21, 20)).toBeNull();
  expect(wilson(-1, 20)).toBeNull();
  expect(wilson(0.5, 20)).toBeNull();
  expect(wilson(1, Number.NaN)).toBeNull();
});

test("all selected rounds contribute, independently of trend display limits", () => {
  const rows = Array.from({ length: 6 }, (_, i) => complete(round(String(i))));
  const before = JSON.stringify(rows);
  const groups = assessmentEvidence([
    ...rows,
    complete(round("practice", protocol("practice", 100))),
    complete(round("level", protocol("assessment", 50))),
    complete(round("volume", protocol("assessment", 100), 40)),
    complete(round("range", protocol("assessment", 100, { minHz: 220, maxHz: 880 }))),
  ]);
  expect(groups).toHaveLength(4);
  expect(groups[0]).toMatchObject({ completed: 6, answered: 120, correct: 60, accuracy: 0.5 });
  expect(groups[0].interval.low).toBeGreaterThan(0.4);
  expect(JSON.stringify(rows)).toBe(before);
});

test("partial scores cannot affect the estimate, invalid and missing counts overlap", () => {
  const run = round("partial");
  run.play();
  run.played();
  run.answer("higher");
  const pending = round("pending");
  pending.play();
  pending.played();
  pending.answer("lower");
  run.play();
  run.stop("cancelled");
  const abandoned = round("left");
  abandoned.stop("abandoned");
  const partial = [pending.snapshot(), run.snapshot(), abandoned.snapshot()];
  expect(assessmentEvidence(partial)).toEqual([]);
  const full = complete(round("done"));
  const [group] = assessmentEvidence([full, ...partial]);
  expect(group).toMatchObject({
    completed: 1,
    answered: 20,
    correct: 10,
    unfinished: 3,
    partialAnswers: 2,
    omissions: 58,
    invalid: 1,
  });
  const expected = wilson(10, 20);
  if (expected === null) throw new Error("Expected a Wilson interval for 10/20");
  expect(group.interval).toEqual(expected);
});
