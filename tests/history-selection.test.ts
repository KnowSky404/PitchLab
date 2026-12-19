import { expect, test } from "bun:test";
import { historySelection } from "../src/features/historySelection";

const row = (date: number, hour: number, module: string) => ({
  startedAt: new Date(2026, 11, date, hour).toISOString(),
  module,
});
const records = [
  row(20, 0, "direction"),
  row(19, 23, "matching"),
  row(19, 0, "direction"),
  row(18, 23, "direction"),
];
const all = () => true;

test("history selection distinguishes an empty device, no match and reversed dates", () => {
  expect(historySelection([], "", "", all)).toEqual({ kind: "empty", rows: [] });
  expect(historySelection(records, "", "", () => false)).toEqual({
    kind: "no-match",
    rows: [],
  });
  expect(historySelection(records, "2026-12-20", "2026-12-19", all)).toEqual({
    kind: "invalid-range",
    rows: [],
  });
});

test("date limits are inclusive in the browser's local calendar and keep other filters", () => {
  expect(historySelection(records, "2026-12-19", "2026-12-19", all).rows).toEqual(
    records.slice(1, 3),
  );
  expect(historySelection(records, "2026-12-19", "", (r) => r.module === "direction").rows).toEqual(
    [records[0], records[2]],
  );
  expect(historySelection(records, "", "2026-12-19", all).rows).toEqual(records.slice(1));
  expect(historySelection(records, "", "", all).rows).toEqual(records);
});
