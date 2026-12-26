import { start, answer, ended, playMore, type Task } from "../../src/domain/training/comparison";
import type { Mode } from "../../src/domain/training/protocol";
import { completedComparison } from "../../src/storage/exercises/comparisons";
export function fixture(task: Task, mode: Mode, id: number, word = 0) {
  let draws = 0;
  let round = start(task, mode, 35, () =>
    draws++ < (mode === "practice" ? 12 : 24) && task !== "gain" ? word : 0,
  );
  for (let i = 0; i < round.pairs.length; i++) {
    if (i) round = playMore(round);
    round = answer(ended(round, 2000 * i + 1200), 0, 2000 * i + 1350);
  }
  return completedComparison(round, {
    startedAt: "2026-01-01T00:00:00.000Z",
    endedAt: "2026-01-01T00:00:48.000Z",
    attemptId: `00000000-0000-4000-8000-${id.toString(16).padStart(12, "0")}`,
    startMs: 0,
    sampleRateHz: 48000,
  });
}
