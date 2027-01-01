import { useLayoutEffect, useRef } from "react";
import { useLocation } from "react-router";
import { equivalent } from "../storage/exchange";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import type { TrainingRecord } from "../storage/schema";
import { exportJSON } from "../storage";
import {
  comparisonLines,
  csv,
  groups,
  progressOnly,
  report,
  vocalStats,
} from "../storage/analysis";
import { tr, t } from "../i18n/locale";
import { vocalGroupLabel, num } from "../i18n/vocal";
import { timestamp, percent } from "../i18n/zh";
import type { Vocal } from "../domain/vocal/session";

function download(content: string, extension: string) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(
    new Blob([content], {
      type: extension.endsWith(".json") ? "application/json" : "text/plain;charset=utf-8",
    }),
  );
  a.download = `pitchlab-${extension}`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
}
// Only an unchanged, mounted selection may use the result of the database check.
// History rebuilds its arrays on every disclosure toggle, including the async
// acknowledgement of the very row whose export the user just activated.
function useReviewedDownload(rows: TrainingRecord[], revision: number) {
  const { historyWarning, verifyHistory, skipped } = useData();
  const { key } = useLocation();
  const selection = { rows, skipped, revision, key };
  const active = useRef<typeof selection | undefined>(undefined);
  useLayoutEffect(() => {
    if (active.current && (historyWarning || !equivalent(active.current, selection, true))) {
      active.current = undefined;
    }
  });
  useLayoutEffect(
    () => () => {
      active.current = undefined;
    },
    [],
  );
  return async (content: () => string, name: string, button?: HTMLButtonElement) => {
    if (historyWarning || active.current) return;
    const details = button?.closest("details");
    if (button && (!button.isConnected || !details?.open)) return;

    const token = { ...selection };
    active.current = token;
    // Native toggle events can coalesce. Catch close/reopen even when the final
    // state is open, but ignore React writing the already-present open attribute.
    const retire = (changes: MutationRecord[]) => {
      if (
        active.current === token &&
        (!details?.open || changes.some((c) => c.oldValue === null))
      ) {
        active.current = undefined;
      }
    };
    const observer = details && new MutationObserver(retire);
    if (details && observer) {
      observer.observe(details, {
        attributes: true,
        attributeFilter: ["open"],
        attributeOldValue: true,
      });
    }
    try {
      const verified = await verifyHistory();
      if (observer) retire(observer.takeRecords());
      if (!verified || active.current !== token) return;
      if (button && (!button.isConnected || button.closest("details") !== details)) return;
      download(content(), name);
    } finally {
      observer?.disconnect();
      if (active.current === token) active.current = undefined;
    }
  };
}
export function SingleExport({ row, revision = 0 }: { row: TrainingRecord; revision?: number }) {
  const save = useReviewedDownload([row], revision);
  return (
    <Button
      variant="outline"
      onClick={(event) => save(() => exportJSON([row]), "session.json", event.currentTarget)}
    >
      {tr("本次 JSON", "Session JSON")}
    </Button>
  );
}
function HistoryImport() {
  const { historyImport } = useData();
  const { state, cancelRead, reset } = historyImport;
  const input = useRef<HTMLInputElement>(null);
  const cancel = useRef<HTMLButtonElement>(null);
  const busy = state === "reading" || state === "saving";
  const wasBusy = useRef(false);
  useLayoutEffect(() => {
    const node = input.current;
    const dismissed = () => void historyImport.select();
    node?.addEventListener("cancel", dismissed);
    return () => node?.removeEventListener("cancel", dismissed);
  }, [historyImport]);
  useLayoutEffect(() => {
    window.addEventListener("pagehide", cancelRead);
    return () => {
      window.removeEventListener("pagehide", cancelRead);
      reset();
      cancelRead();
    };
  }, [cancelRead, reset]);
  useLayoutEffect(() => {
    if (
      document.hasFocus() &&
      (document.activeElement === document.body || document.activeElement === input.current)
    ) {
      if (state === "reading") cancel.current?.focus();
      else if (wasBusy.current && !busy) input.current?.focus();
    }
    wasBusy.current = busy;
  }, [busy, state]);
  const message = {
    idle: "",
    reading: tr("正在读取文件…", "Reading file…"),
    saving: tr("正在导入记录，请稍候…", "Importing sessions…"),
    cancelled: tr("已取消导入，记录未更改。", "Import cancelled. Sessions unchanged."),
    complete: tr("导入完成", "Import complete"),
    failed: tr(
      "导入失败。请检查文件、版本、记录冲突或存储空间。",
      "Import failed. Check the file, versions, conflicting records or storage space.",
    ),
    "refresh-failed": tr(
      "记录已导入，但训练记录刷新失败。请重新加载页面核对。",
      "Import committed. History failed to refresh. Reload the page to check your sessions.",
    ),
  }[state];
  return (
    <>
      <label>
        {tr("导入 JSON", "Import JSON")}
        <input
          ref={input}
          className="block max-w-full min-h-11"
          type="file"
          accept=".json"
          disabled={busy}
          onClick={reset}
          onChange={(e) => {
            const file = e.target.files?.[0];
            e.target.value = "";
            void historyImport.select(file);
          }}
        />
      </label>
      {state === "reading" && (
        <Button ref={cancel} type="button" variant="outline" onClick={cancelRead}>
          {tr("取消导入", "Cancel import")}
        </Button>
      )}
      <small role="status" aria-atomic="true">
        {message}
      </small>
    </>
  );
}
export function Export({ rows, revision }: { rows: TrainingRecord[]; revision: number }) {
  const { skipped, historyWarning } = useData();
  const save = useReviewedDownload(rows, revision);
  const disabled = !!historyWarning || !rows.length;
  return (
    <div className="exports">
      <small aria-live="polite">
        {historyWarning === "unverified"
          ? tr(
              "记录未核实，已隐藏列表并暂停所选导出。请重新加载页面。",
              "History could not be verified. The list and selected exports are unavailable. Reload the page.",
            )
          : historyWarning === "pending"
            ? tr(
                "正在刷新记录，暂时无法导出所选记录。",
                "Refreshing history. Selected exports are paused.",
              )
            : tr(`当前选择 · ${rows.length}`, `Selection · ${rows.length}`)}
      </small>
      <Button
        variant="outline"
        disabled={disabled}
        onClick={() => !disabled && save(() => exportJSON(rows, skipped), "selection.json")}
      >
        {tr("所选 JSON", "Selected JSON")}
      </Button>
      <Button
        variant="outline"
        disabled={disabled}
        onClick={() => !disabled && save(() => csv(rows, false), "sessions.csv")}
      >
        {tr("会话 CSV", "Sessions CSV")}
      </Button>
      <Button
        variant="outline"
        disabled={disabled}
        onClick={() => !disabled && save(() => csv(rows, true), "trials.csv")}
      >
        {tr("逐题 CSV", "Trials CSV")}
      </Button>
      <Button
        variant="outline"
        disabled={disabled}
        onClick={() => !disabled && save(() => report(rows), "report.md")}
      >
        {tr("分析报告", "Analysis report")} (.md)
      </Button>
      <HistoryImport />
      {rows.some(progressOnly) && (
        <small className="w-full">
          {tr(
            "未完成的音高辨别测评在 CSV 中保留进度，成绩、回答和音对数据留空。JSON 备份保留原始记录。",
            "For unfinished Pitch Direction assessments, CSV keeps progress and leaves scores, answers and tone pairs blank. JSON backups retain the original records.",
          )}
        </small>
      )}
    </div>
  );
}
function mean(values: (number | null)[]) {
  const a = values.filter((x) => x !== null);
  return a.length ? a.reduce((x, y) => x + y, 0) / a.length : null;
}
function series(s: Vocal) {
  const a = vocalStats(s);
  return [
    [tr("有效覆盖 (%)", "Coverage (%)"), mean(a.coverage), 100],
    [
      tr("达标率 (%)", "Success (%)"),
      s.summary.successRate === null ? null : s.summary.successRate * 100,
      100,
    ],
    [`${tr("波动标准差", "SD")} (${t("音分")})`, mean(a.stability), 0],
    ...(s.module === "matching"
      ? [
          [`${tr("初始绝对误差", "Initial absolute error")} (${t("音分")})`, mean(a.initial), 0],
          [`${tr("平均绝对误差", "MAE")} (${t("音分")})`, mean(a.mae), 0],
          [`${tr("达标用时", "Time to hold")} (ms)`, mean(a.hold), 5000],
        ]
      : [
          [
            tr("方向或保持正确 (%)", "Direction or steady (%)"),
            s.summary.measurable ? (a.direction * 100) / s.summary.measurable : null,
            100,
          ],
        ]),
  ] as [string, number | null, number][];
}
export function VocalTrends({
  rows,
  overview = false,
}: {
  rows: TrainingRecord[];
  overview?: boolean;
}) {
  const allGroups = groups(rows.filter((s) => s.module !== "direction"));
  const blocks = overview ? allGroups.slice(0, 3) : allGroups;
  const comparisons = overview ? [] : comparisonLines(rows);
  if (!blocks.length) return null;
  return (
    <section className="panel stack">
      <h2>{tr("发声表现", "Vocal performance")}</h2>
      <small>
        {tr(
          "按协议、反馈、音量与采集条件分组。由早到晚展示最近五次完整训练的逐题均值，缺测显示为 —。",
          "Separate groups by protocol, feedback, volume and capture conditions. Trial averages for the last five complete sessions, oldest first. Missing values appear as —.",
        )}
      </small>
      {overview && (
        <small>
          {tr(
            "总览最多展示最近 3 组；完整分组和同条件比较见训练记录。",
            "The dashboard shows up to three recent groups. See History for all groups and matched comparisons.",
          )}
        </small>
      )}
      {comparisons.length > 0 && (
        <div>
          <h3>
            {tr(
              "同条件、未重播的达标题数 / 可测题数",
              "Matched conditions without replay · successes / measurable trials",
            )}
          </h3>
          <p className="whitespace-pre-line">{comparisons.join("\n")}</p>
        </div>
      )}
      {blocks.map((group) => {
        const s = group[0],
          c = s.protocol.config;
        const recent = group.slice(0, 5).reverse();
        const metrics = recent.map(series);
        return (
          <div key={s.sessionId}>
            <h3>
              {vocalGroupLabel(s)} · n={group.length}
            </h3>
            <small>
              {s.capture.rateHz} Hz · {t("音量")} {s.volume}%{" "}
              {c.kind === "matching" && ` · ${c.minHz}–${c.maxHz} Hz`} ·{" "}
              {Object.values(s.conditions).filter(Boolean).join(" · ")}
            </small>
            <div className="overflow-x-auto">
              <table>
                <thead>
                  <tr>
                    <th>{tr("指标", "Measure")}</th>
                    {recent.map((x) => (
                      <th key={x.sessionId}>
                        {timestamp(x.startedAt)} · {x.summary.measurable}/{x.protocol.trialCount}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {metrics[0].map(([label, , limit], i) => {
                    const max = limit || Math.max(1, ...metrics.map((list) => list[i][1] ?? 0));
                    return (
                      <tr key={label}>
                        <th>{label}</th>
                        {recent.map((x, j) => {
                          const v = metrics[j][i][1];
                          return (
                            <td key={x.sessionId}>
                              {v !== null && <meter aria-label={label} value={v} max={max} />}{" "}
                              {num(v)}
                            </td>
                          );
                        })}
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </div>
        );
      })}
    </section>
  );
}
export function sessionPercent(s: TrainingRecord) {
  return percent(s.module === "direction" ? s.summary.accuracy : s.summary.successRate);
}
