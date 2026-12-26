import type { ToneEvent } from "../../audio/toneSchedule";

export const practiceLength = 8;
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

// Eight unscored questions. The protocol supplies immutable events and derives
// feedback from them. The block retains only the current response.
export function twoChoicePractice<
  Id extends string,
  C extends string,
  P extends readonly ToneEvent[],
>(
  protocolId: Id,
  choices: readonly [C, C],
  create: (choice: C, word: Word, withinChoice: number) => P,
) {
  if (choices[0] === choices[1]) throw RangeError("Expected distinct choices");
  type Practice = Readonly<{
    protocolId: Id;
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
    const perChoice = practiceLength / 2;
    const prompts = Array.from({ length: practiceLength }, (_, i) =>
      create(choices[i < perChoice ? 0 : 1], word, i % perChoice),
    );
    for (let i = prompts.length - 1; i > 0; i--) {
      const j = sample(i + 1, word);
      [prompts[i], prompts[j]] = [prompts[j], prompts[i]];
    }
    return Object.freeze({
      protocolId,
      version: 1,
      volume,
      prompts: Object.freeze(prompts),
      index: 0,
      replays: 0,
      phase: "playing",
    });
  }
  function ended(r: Practice): Practice {
    if (r.phase !== "playing") throw Error("Unexpected end");
    return Object.freeze({ ...r, phase: "ready" });
  }
  function playMore(r: Practice): Practice {
    if (r.phase === "feedback" && r.index < practiceLength - 1)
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
    if (r.phase !== "ready" || !choices.includes(response)) throw Error("Invalid response");
    return Object.freeze({
      ...r,
      response,
      phase: r.index === practiceLength - 1 ? "done" : "feedback",
    });
  }
  return { start, ended, playMore, answer };
}
