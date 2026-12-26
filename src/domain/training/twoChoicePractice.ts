import type { ToneEvent } from "../../audio/toneSchedule";

const perChoice = 4;
export const practiceLength = perChoice * 2;
export const replayLimit = 2;
type Word = () => number;

export function sample(count: number, word: Word) {
  const range = 2 ** 32;
  if (!Number.isInteger(count) || count < 1 || count > range) throw RangeError("Invalid range");
  for (let attempt = 0; attempt < 32; attempt++) {
    const x = word();
    if (!Number.isInteger(x) || x < 0 || x >= range) throw RangeError("Expected uint32");
    if (x < range - (range % count)) return x % count;
  }
  throw Error("Random source unavailable");
}

export function twoChoicePractice<
  Id extends string,
  C extends string,
  P extends readonly ToneEvent[],
>(
  protocolId: Id,
  choices: readonly [C, C],
  create: (choice: C, word: Word, withinChoice: number) => P,
) {
  return balancedPractice(protocolId, choices, create);
}

// Four presentations per alternative. Preserve the original draw order by
// generating one category at a time and then shuffling the entire block.
export function balancedPractice<
  Id extends string,
  C extends string,
  P extends readonly ToneEvent[],
>(
  protocolId: Id,
  options: readonly [C, C] | readonly [C, C, C],
  create: (choice: C, word: Word, withinChoice: number) => P,
) {
  const choices = Object.freeze([...options]);
  if ((choices.length !== 2 && choices.length !== 3) || new Set(choices).size !== choices.length)
    throw RangeError("Expected two or three distinct choices");
  type Practice = Readonly<{
    protocolId: Id;
    choices: readonly C[];
    version: 1;
    volume: number;
    prompts: readonly P[];
    index: number;
    replays: number;
    phase: "playing" | "ready" | "feedback" | "done";
    response?: C;
  }>;
  function start(volume: number, word: Word): Practice {
    if (!Number.isInteger(volume) || volume < 1 || volume > 100) throw RangeError("Invalid volume");
    const prompts = Array.from({ length: choices.length * perChoice }, (_, i) =>
      create(choices[Math.floor(i / perChoice)], word, i % perChoice),
    );
    for (let i = prompts.length - 1; i > 0; i--) {
      const j = sample(i + 1, word);
      [prompts[i], prompts[j]] = [prompts[j], prompts[i]];
    }
    return Object.freeze({
      protocolId,
      choices,
      version: 1,
      volume,
      prompts: Object.freeze(prompts),
      index: 0,
      replays: 0,
      phase: "playing",
    });
  }
  function checkSet(r: Practice) {
    if (
      r.choices !== choices ||
      r.protocolId !== protocolId ||
      r.prompts.length !== choices.length * perChoice
    )
      throw RangeError("Wrong practice set");
  }
  function ended(r: Practice): Practice {
    checkSet(r);
    if (r.phase !== "playing") throw Error("Unexpected end");
    return Object.freeze({ ...r, phase: "ready" });
  }
  function playMore(r: Practice): Practice {
    checkSet(r);
    if (r.phase === "feedback" && r.index < r.prompts.length - 1)
      return Object.freeze({
        ...r,
        index: r.index + 1,
        replays: 0,
        phase: "playing",
        response: undefined,
      });
    if (r.phase !== "ready" || r.replays >= replayLimit) throw Error("No replay");
    return Object.freeze({ ...r, replays: r.replays + 1, phase: "playing" });
  }
  function answer(r: Practice, response: C): Practice {
    checkSet(r);
    if (r.phase !== "ready" || !choices.includes(response)) throw Error("Invalid response");
    return Object.freeze({
      ...r,
      response,
      phase: r.index === r.prompts.length - 1 ? "done" : "feedback",
    });
  }
  return { choices, start, ended, playMore, answer };
}
