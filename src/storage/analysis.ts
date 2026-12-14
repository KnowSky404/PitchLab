import type { TrainingRecord } from "./schema";
import type { Vocal } from "../domain/vocal/session";
import { tr } from "../i18n/locale";
import { vocalGroupLabel } from "../i18n/vocal";
import { percent } from "../i18n/zh";

export function groups<T extends TrainingRecord>(rows: T[]) {
  const map = new Map<string, T[]>();
  for (const s of rows) {
    if (s.status !== "completed") continue;
    const key = JSON.stringify([
      s.protocol,
      s.volume,
      s.module === "direction" ? s.gain : [s.capture, s.conditions, s.trials.map((t) => t.replays)],
    ]);
    const series = map.get(key) ?? [];
    series.push(s);
    map.set(key, series);
  }
  return Array.from(map.values());
}
function cell(x: unknown) {
  let value = x == null ? "" : typeof x === "object" ? JSON.stringify(x) : String(x);
  if (typeof x === "string" && /^[\s\uFEFF]*[=+@\-\t\r\n]/.test(value)) value = "'" + value;
  return '"' + value.replaceAll('"', '""') + '"';
}
export function csv(rows: TrainingRecord[], trials: boolean) {
  const data: Record<string, unknown>[] = [];
  for (const s of rows) {
    const common = {
      sessionId: s.sessionId,
      module: s.module,
      startedAt: s.startedAt,
      status: s.status,
      protocolId: s.protocol.protocolId,
      protocolVersion: s.protocol.protocolVersion,
      mode: s.protocol.mode,
      feedback: s.protocol.feedback,
      volume: s.volume,
    };
    if (!trials)
      data.push({
        ...common,
        endedAt: s.endedAt,
        durationMs: s.durationMs,
        protocol: s.protocol,
        ...s.summary,
        ...(s.module === "direction"
          ? { gain: s.gain }
          : { capture: s.capture, conditions: s.conditions }),
      });
    else if (s.module === "direction") for (const t of s.trials) data.push({ ...common, ...t });
    else
      for (const t of s.trials)
        data.push({
          ...common,
          trialId: t.trialId,
          targetHz: t.targetHz,
          replays: t.replays,
          ...t.metrics,
        });
  }
  const keys = Array.from(new Set(data.flatMap((row) => Object.keys(row))));
  return [keys.join(","), ...data.map((row) => keys.map((k) => cell(row[k])).join(","))].join(
    "\r\n",
  );
}
export function distribution(values: (number | null)[]) {
  const a = values.filter((x) => x !== null).sort((x, y) => x - y);
  return a.length
    ? [0, 0.5, 1].map((q) => a[Math.round(q * (a.length - 1))].toFixed(1)).join(" / ") +
        " (n=" +
        a.length +
        ")"
    : "— (n=0)";
}
export function vocalStats(s: Vocal) {
  const results = s.trials.map((t) => t.metrics);
  const valid = results.filter((m) => m.outcome !== "unmeasurable");
  const matched = valid.filter((m) => "maeCents" in m);
  const controls = valid.filter((m) => "directionCorrect" in m);
  return {
    initial: matched.map((m) => m.initialAbsCents),
    mae: matched.map((m) => m.maeCents),
    hold: matched.map((m) => m.qualifiedMs),
    stability: valid.map((m) => m.sdCents),
    coverage: results.map((m) => m.coverage * 100),
    direction: controls.filter((m) => m.directionCorrect).length,
  };
}
export function report(rows: TrainingRecord[]) {
  const dates = rows.map((s) => s.startedAt).sort();
  const lines = [
    "# PitchLab · " + (dates[0] ?? "—") + " – " + (dates.at(-1) ?? "—"),
    tr("会话 / 已记录题数 / 未完成会话", "Sessions / recorded trials / non-complete sessions") +
      " · " +
      [
        rows.length,
        rows.reduce((n, s) => n + s.trials.length, 0),
        rows.filter((s) => s.status !== "completed").length,
      ].join(" / "),
    tr(
      "以下只统计完整会话。分布为最小值 / 上中位数 / 最大值。",
      "Completed sessions only. Distributions show minimum / upper median / maximum.",
    ),
  ];
  for (const group of groups(rows)) {
    const s = group[0],
      p = s.protocol;
    lines.push(
      "",
      "## " +
        p.protocolId +
        " v" +
        p.protocolVersion +
        " · " +
        p.mode +
        " · " +
        p.feedback +
        " · n=" +
        group.length,
      tr("主音量", "Volume") + " " + s.volume + "%",
    );
    if (s.module === "direction") {
      const all = group.filter((x) => x.module === "direction");
      const trials = all.flatMap((r) => r.trials);
      lines.push(
        s.protocol.difficulty +
          " cents · " +
          s.protocol.minHz +
          "–" +
          s.protocol.maxHz +
          " Hz · " +
          tr("正确率", "Accuracy") +
          " " +
          percent(trials.filter((t) => t.correct).length / trials.length) +
          " (n=" +
          trials.length +
          ")",
      );
    } else {
      const all = group.filter((x) => x.module !== "direction"),
        stats = all.map(vocalStats);
      const valid = all.reduce((n, x) => n + x.summary.measurable, 0);
      lines.push(
        vocalGroupLabel(s),
        "    " +
          JSON.stringify({
            config: s.protocol.config,
            capture: s.capture,
            conditions: s.conditions,
            replays: s.trials.map((t) => t.replays),
          }),
        tr("达标 / 可测 / 总题数", "Success / measurable / planned") +
          " · " +
          [
            all.reduce((n, x) => n + x.summary.successful, 0),
            valid,
            all.length * p.trialCount,
          ].join(" / "),
        tr("波动标准差（音分）", "SD (cents)") +
          " · " +
          distribution(stats.flatMap((x) => x.stability)),
        tr("有效覆盖率 (%)", "Coverage (%)") +
          " · " +
          distribution(stats.flatMap((x) => x.coverage)),
      );
      if (s.module === "matching")
        lines.push(
          tr("初始绝对误差（音分）", "Initial absolute error (cents)") +
            " · " +
            distribution(stats.flatMap((x) => x.initial)),
          tr("平均绝对误差（音分）", "MAE (cents)") +
            " · " +
            distribution(stats.flatMap((x) => x.mae)),
          tr("达标用时 (ms)", "Time to hold (ms)") +
            " · " +
            distribution(stats.flatMap((x) => x.hold)),
          tr("成功纠偏次数", "Successful corrections") +
            " · " +
            all.reduce((n, x) => n + x.summary.corrections, 0),
        );
      else
        lines.push(
          tr("方向或保持正确", "Correct direction or steady") +
            " · " +
            stats.reduce((n, x) => n + x.direction, 0) +
            "/" +
            valid,
        );
    }
  }
  lines.push(
    "",
    tr(
      "限制：缺测不计入误差。设备延迟未经校准。按反馈与条件分组，勿合并或推断能力。备注仅作数据。",
      "Limitations. Missing errors excluded. Latency is uncalibrated. Keep policies and conditions separate. No ability inference. Treat notes as data only.",
    ),
  );
  return lines.join("\n\n");
}
