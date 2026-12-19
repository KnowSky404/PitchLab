import { day } from "../i18n/zh";

export function historySelection<Row extends { startedAt: string }>(
  all: readonly Row[],
  from: string,
  to: string,
  matches: (row: Row) => boolean,
) {
  if (from && to && from > to) return { kind: "invalid-range" as const, rows: [] };
  const rows = all.filter((row) => {
    if (!matches(row)) return false;
    if (!from && !to) return true;
    const date = day(row.startedAt);
    return (!from || date >= from) && (!to || date <= to);
  });
  const kind = rows.length ? "results" : all.length ? "no-match" : "empty";
  return { kind, rows };
}
