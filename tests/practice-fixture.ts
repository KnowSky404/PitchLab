import {
  direction,
  generate,
  protocol,
  type Level,
  type Mode,
} from "../src/domain/training/protocol";
import type { Session } from "../src/domain/training/session";

// Synthetic Web rounds with deterministic pairs, scores and start order.
export function round(
  order: number,
  correct: number,
  level: Level = 200,
  volume = 35,
  mode: Mode = "practice",
): Session {
  const p = protocol(mode, level);
  const sessionId = `fixture-${order}`;
  const count = p.trialCount;
  return {
    schemaVersion: 1,
    appVersion: "fixture",
    module: "direction",
    status: "completed",
    sessionId,
    protocol: p,
    volume,
    gain: (p.peakGain * volume) / 100,
    volumeChange: null,
    startedAt: new Date(order * 60000).toISOString(),
    endedAt: new Date(order * 60000 + 30000).toISOString(),
    durationMs: 30000,
    trials: generate(p, () => 0.25).map((pair, i) => {
      const answer = direction(pair);
      return {
        ...pair,
        order: i + 1,
        trialId: `${sessionId}-${i + 1}`,
        response: i < correct ? answer : answer === "higher" ? "lower" : "higher",
        correct: i < correct,
        responseTimeMs: 200,
        replayCount: 0,
        valid: true,
        reason: null,
      };
    }),
    summary: {
      answered: count,
      correct,
      accuracy: correct / count,
      invalid: 0,
      valid: count,
      omissions: 0,
      meanMs: 200,
      medianMs: 200,
    },
  };
}
