import { expect, test } from "bun:test";
import { Training, type Session } from "../src/domain/training/session";
import { protocol, type Mode } from "../src/domain/training/protocol";
import { csv, report } from "../src/storage/analysis";
import { exportJSON } from "../src/storage";

function fixture(status: Session["status"], mode: Mode = "assessment") {
  const round = new Training(protocol(mode, 100), 35, mode + status, () => 0.25, {
    now: () => 1000,
    iso: () => new Date(0).toISOString(),
  });
  do {
    round.play();
    round.played();
    round.answer("higher");
  } while (status === "completed" && round.state !== "finished");
  if (status === "abandoned") round.stop("abandoned");
  if (status === "invalid") {
    round.play();
    round.stop("cancelled");
  }
  return round.snapshot();
}

function cells(text: string) {
  const [header, ...lines] = text.split("\r\n");
  const keys = header.split(",");
  return lines.map((line) => {
    const values = line.match(/"(?:[^"]|"")*"/g) ?? [];
    expect(values.length).toBe(keys.length);
    return Object.fromEntries(keys.map((key, i) => [key, values[i].slice(1, -1)]));
  });
}

test("mixed CSV keeps attempts and neutral progress without grading unfinished assessments", () => {
  const partial = [fixture("incomplete"), fixture("abandoned"), fixture("invalid")];
  const complete = fixture("completed");
  const practice = fixture("abandoned", "practice");
  const rows = [...partial, complete, practice];
  const original = structuredClone(rows);
  const sessions = cells(csv(rows, false));
  const trials = cells(csv(rows, true));
  expect(sessions).toHaveLength(rows.length);
  expect(trials).toHaveLength(25);
  for (const row of partial) {
    expect(sessions.find((x) => x.sessionId === row.sessionId)).toMatchObject({
      status: row.status,
      answered: "1",
      omissions: "19",
      correct: "",
      accuracy: "",
    });
    const attempts = trials.filter((x) => x.sessionId === row.sessionId);
    expect(attempts).toHaveLength(row.trials.length);
    for (const attempt of attempts)
      expect(attempt).toMatchObject({
        firstHz: "",
        secondHz: "",
        signedCents: "",
        response: "",
        correct: "",
      });
  }
  for (const row of [complete, practice]) {
    expect(sessions.find((x) => x.sessionId === row.sessionId)?.accuracy).toBe(
      String(row.summary.accuracy),
    );
    const trial = row.trials[0];
    expect(trials.find((x) => x.sessionId === row.sessionId)).toMatchObject({
      firstHz: String(trial.firstHz),
      secondHz: String(trial.secondHz),
      signedCents: String(trial.signedCents),
      response: "higher",
      correct: String(trial.correct),
    });
  }
  expect(JSON.parse(exportJSON(rows)).sessions).toEqual(original);
});

test("Markdown counts unfinished work but grades only complete assessments", () => {
  const partial = [fixture("incomplete"), fixture("abandoned"), fixture("invalid")];
  const progress = report(partial);
  expect(progress).toContain("3 / 4 / 3");
  expect(progress).not.toMatch(/%| Hz|正确率|Accuracy/);
  expect(report([...partial, fixture("completed")])).toContain("50% (n=20)");
});
