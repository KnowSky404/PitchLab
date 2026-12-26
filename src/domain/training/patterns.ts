import type { ToneEvent } from "../../audio/toneSchedule";
import { ms, pulse } from "./pulse";
import { twoChoicePractice } from "./twoChoicePractice";

export const finishMs = ms(9);
export type Pattern = "steady" | "delayed";
type Choice = "same" | "different";

const grids = [0, 5].map((offset) => ({
  steady: [0, 1, 2, 3].map((beat) => ms(offset + beat)),
  delayed: [0, 1, 2.5, 3].map((beat) => ms(offset + beat)),
}));

export function prompt(first: Pattern, second: Pattern) {
  if (!Object.hasOwn(grids[0], first) || !Object.hasOwn(grids[1], second))
    throw RangeError("Invalid rhythm");
  return Object.freeze([...grids[0][first], ...grids[1][second]].map(pulse));
}

// Compare absolute offsets from a single origin. Subtracting the second group's
// start from floating-point millisecond offsets can change the low bits.
export function patternsOf(events: readonly ToneEvent[]) {
  if (events.length !== 8) throw RangeError("Expected eight pulses");
  function read(group: number): Pattern {
    for (const pattern of ["steady", "delayed"] as const) {
      if (grids[group][pattern].every((ms, i) => ms === events[group * 4 + i]?.onsetMs))
        return pattern;
    }
    throw RangeError("Invalid rhythm grid");
  }
  const first = read(0);
  const second = read(1);
  const choice: Choice = first === second ? "same" : "different";
  return { first, second, choice };
}

export const { start, ended, playMore, answer } = twoChoicePractice(
  "rhythm-patterns",
  ["same", "different"],
  (choice, _word, index) => {
    // Within each answer, alternate the first pattern before the full shuffle.
    const first = index % 2 === 0 ? "steady" : "delayed";
    const other = first === "steady" ? "delayed" : "steady";
    return prompt(first, choice === "same" ? first : other);
  },
);

export function feedback(r: ReturnType<typeof start>) {
  if (r.phase !== "feedback" && r.phase !== "done") return null;
  const patterns = patternsOf(r.prompts[r.index]);
  return { ...patterns, correct: r.response === patterns.choice };
}
