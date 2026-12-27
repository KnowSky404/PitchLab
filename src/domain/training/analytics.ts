import { levels, type Level } from "./protocol";
import { comparable, type Session } from "./session";

// Sync accepts every integer percentage in its supported range. Keep an
// existing non-preset target visible without changing the stored preference.
export function practiceTargets(selected: number) {
  return [...new Set([60, 70, 80, 90, 100, selected])].sort((a, b) => a - b);
}

// Input is newest first. Never pool modes or mix conditions within a series.
export function trends(rows: Session[]) {
  const groups: Session[][] = [];
  for (const s of rows) {
    if (s.status !== "completed") continue;
    const group = groups.find((g) => comparable(g[0], s));
    if (group) group.push(s);
    else groups.push([s]);
  }
  return groups.filter((g) => g.length >= 2);
}
export type Recommendation = Readonly<{
  practice: readonly Session[];
  last: Session | undefined;
  next: Level;
  advanced: boolean;
  goalMet: boolean;
  // Newest first. Expose only the scores used by this decision.
  evidence: readonly Readonly<Pick<Session["summary"], "correct" | "answered">>[];
}>;

export function recommend(rows: Session[], target: number): Recommendation {
  const practice = rows.filter((s) => s.status === "completed" && s.protocol.mode === "practice");
  const last = practice[0];
  if (!last)
    return { practice, last: undefined, next: 1200, advanced: false, goalMet: false, evidence: [] };
  const recent = practice.filter((s) => comparable(s, last)).slice(0, 2);
  const goalMet =
    recent.length === 2 &&
    recent.every((s) => s.summary.accuracy !== null && s.summary.accuracy * 100 >= target);
  const current = last.protocol.difficulty;
  const next = goalMet ? (levels[levels.indexOf(current) + 1] ?? current) : current;
  const evidence = recent.map(({ summary: { correct, answered } }) => ({ correct, answered }));
  return { practice, last, next, advanced: next < current, goalMet, evidence };
}
