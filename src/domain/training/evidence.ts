import type { Session } from "./session";

// Approximate 95% limits under an independent, constant-probability model.
export function wilson(correct: number, n: number) {
  if (!Number.isSafeInteger(n) || n <= 0) return null;
  if (!Number.isSafeInteger(correct) || correct < 0 || correct > n) return null;
  const z = 1.96;
  const p = correct / n;
  const divisor = 1 + (z * z) / n;
  const center = (p + (z * z) / (2 * n)) / divisor;
  const radius = (z * Math.sqrt((p * (1 - p) + (z * z) / (4 * n)) / n)) / divisor;
  return {
    low: correct === 0 ? 0 : Math.max(0, center - radius),
    high: correct === n ? 1 : Math.min(1, center + radius),
  };
}

function counts({ protocol, volume, gain }: Session) {
  return {
    protocol,
    volume,
    gain,
    completed: 0,
    correct: 0,
    answered: 0,
    unfinished: 0,
    partialAnswers: 0,
    omissions: 0,
    invalid: 0,
  };
}

// parseSession reconstructs the canonical v1 protocol and recomputes each summary.
// Unlike trends, include a single completed round and retain all filtered observations.
export function assessmentEvidence(rows: readonly Session[]) {
  const strata = new Map<string, ReturnType<typeof counts>>();
  for (const row of rows) {
    const { protocol, volume, gain, summary } = row;
    if (protocol.mode !== "assessment" || protocol.gainPolicy !== "fixed") continue;
    if (protocol.protocolId !== "pitch-direction" || protocol.protocolVersion !== 1) continue;
    const key = JSON.stringify([protocol, volume, gain]);
    const group = strata.get(key) ?? counts(row);
    strata.set(key, group);
    if (row.status === "completed") {
      group.completed++;
      group.correct += summary.correct;
      group.answered += summary.answered;
    } else {
      group.unfinished++;
      group.partialAnswers += summary.answered;
      group.omissions += summary.omissions;
      group.invalid += summary.invalid;
    }
  }
  return Array.from(strata, ([key, group]) => {
    const interval = wilson(group.correct, group.answered);
    return interval ? { key, ...group, interval, accuracy: group.correct / group.answered } : null;
  }).filter((group) => group !== null);
}
