import { type Ref, type ToggleEvent, useEffect, useState } from "react";
import { LocalLink } from "./LocalLink";
import { local } from "../i18n/localResults";
import { AssessmentEvidence } from "./AssessmentEvidence";
import { SingleExport, Export, VocalTrends, sessionPercent } from "./Analysis";
import { Results, vocalTitle } from "./PitchPlot";
import { modules, feedback, movements } from "../i18n/vocal";
import type { TrainingRecord } from "../storage/schema";
import { t, tr } from "../i18n/locale";
import { ClipboardList, Trash2, Download, ChevronDown } from "lucide-react";

import { useData } from "../app/data";
import { Button } from "../components/Button";
import { trends } from "../domain/training/analytics";
import type { Session } from "../domain/training/session";
import { levels } from "../domain/training/protocol";
import { answers, duration, modes, percent, reasons, statuses, timestamp } from "../i18n/zh";

import { progressOnly } from "../storage/analysis";
import { equivalent } from "../storage/exchange";
import { historySelection } from "./historySelection";

export function ResponseTiming({ s }: { s: Session }) {
  const a = s.summary;
  return (
    <>
      <span>
        {t("用时")} {duration(s.durationMs)}
      </span>
      <span>
        {t("平均反应")} {a.meanMs === null ? "—" : `${Math.round(a.meanMs)} ms`}
      </span>
      <span>
        {t("反应中位数")} {a.medianMs === null ? "—" : `${Math.round(a.medianMs)} ms`}
      </span>
    </>
  );
}

export function Summary({ s, compact = false }: { s: Session; compact?: boolean }) {
  const a = s.summary;
  return (
    <div className="summary">
      <span>
        {t("正确率")} <b>{percent(a.accuracy)}</b>
      </span>
      <span>
        {t("答对")} {a.correct} / {a.answered}
      </span>
      <span>
        {t("有效")} {a.valid} {t("· 无效")} {a.invalid} {t("· 缺答")} {a.omissions}
      </span>
      {!compact && <ResponseTiming s={s} />}
    </div>
  );
}
export function TrialDetails({ s }: { s: Session }) {
  if (progressOnly(s)) return null;
  const p = s.protocol;
  return (
    <>
      <p className="metadata">
        {p.protocolId} v{p.protocolVersion} · {p.trialCount} {t("题 ·")} {p.minHz}–{p.maxHz} Hz · A4
        = {p.tuningHz} {t("Hz · 正弦波")} {p.durationMs} {t("ms · 间隔")} {p.gapMs}{" "}
        {t("ms · 固定增益")} {s.gain.toFixed(4)} {t("· 音量")} {s.volume}% ·{" "}
        {p.replay ? t("可重播，立即反馈") : t("不可重播，结束反馈")}
      </p>
      {/* biome-ignore lint/a11y/noNoninteractiveTabindex: A keyboard user needs to scroll the wide trial table on narrow screens. */}
      <section className="overflow-x-auto" aria-label={t("逐题记录")} tabIndex={0}>
        <table>
          <caption className="text-start">{t("逐题记录")}</caption>
          <thead>
            <tr>
              {[
                t("题号"),
                t("频率 (Hz)"),
                t("音分"),
                t("回答"),
                t("结果"),
                t("反应 (ms)"),
                t("重播"),
              ].map((h) => (
                <th key={h}>{h}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {s.trials.map((trial) => (
              <tr key={trial.trialId}>
                <td>{trial.order}</td>
                <td>
                  {trial.firstHz.toFixed(2)} → {trial.secondHz.toFixed(2)}
                </td>
                <td>{trial.signedCents}</td>
                <td>{trial.response ? answers[trial.response] : "—"}</td>
                <td>
                  {trial.reason
                    ? reasons[trial.reason]
                    : trial.correct === null
                      ? t("缺答")
                      : trial.correct
                        ? t("正确")
                        : t("错误")}
                </td>
                <td>{trial.responseTimeMs === null ? "—" : Math.round(trial.responseTimeMs)}</td>
                <td>{trial.replayCount}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </section>
    </>
  );
}

type Expansion = {
  revision: number;
  open: ReadonlySet<string>;
  toggle: (id: string, expanded: boolean) => void;
};

export function Records({
  rows,
  target,
  expansion,
}: {
  rows: TrainingRecord[];
  target?: { sessionId: string; ref: Ref<HTMLDetailsElement> };
  expansion?: Expansion;
}) {
  const { remove } = useData();
  if (!rows.length)
    return (
      <div className="empty">
        <ClipboardList size={42} />
        {t("暂无训练记录")}
      </div>
    );
  return rows.map((s) => {
    const disclosure = {
      ref: target?.sessionId === s.sessionId ? target.ref : undefined,
      open: expansion?.open.has(s.sessionId),
      onToggle: (event: ToggleEvent<HTMLDetailsElement>) => {
        const details = event.currentTarget;
        if (details.isConnected) expansion?.toggle(s.sessionId, details.open);
      },
    };
    if (s.module !== "direction")
      return (
        <details className="record-row" key={s.sessionId} {...disclosure}>
          <summary>
            <span>
              <strong>{vocalTitle(s)}</strong>
              <small>
                {timestamp(s.startedAt)} · {statuses[s.status]}
              </small>
            </span>
            <b className="ml-auto record-score">
              {s.status === "completed" ? sessionPercent(s) : "—"}
            </b>
            <ChevronDown size={18} />
          </summary>
          <Results s={s} />
          <SingleExport row={s} revision={expansion?.revision} />{" "}
          <Button variant="danger" onClick={() => remove(s.sessionId)}>
            <Trash2 />
            {t("删除记录")}
          </Button>
        </details>
      );
    const p = s.protocol;
    const limited = progressOnly(s);
    return (
      <details className="record-row" key={s.sessionId} {...disclosure}>
        <summary>
          <span>
            <strong>
              {t("音高辨别 ·")} {modes[p.mode]} · {p.difficulty} {t("音分")}
            </strong>
            <small>
              {timestamp(s.startedAt)} · {statuses[s.status]}
            </small>
          </span>
          <b className={limited ? "ml-auto" : "ml-auto record-score"}>
            {limited ? (
              <>
                {t("已作答")} {s.summary.answered} / {p.trialCount}
              </>
            ) : (
              percent(s.summary.accuracy)
            )}
          </b>
          <ChevronDown size={18} />
        </summary>
        {s.volumeChange && (
          <p>
            {t("音量调整为")} {s.volumeChange.to}
            {t("%，训练已中止。")}
          </p>
        )}
        {limited ? (
          <>
            <p>
              {tr(
                "完成测评后才显示成绩和逐题记录。",
                "Scores and trial details are shown only for completed assessments.",
              )}
            </p>
            <small>
              {t("有效")} {s.summary.valid} {t("· 无效")} {s.summary.invalid} {t("· 缺答")}{" "}
              {s.summary.omissions} · {t("用时")} {duration(s.durationMs)}
            </small>
          </>
        ) : (
          <>
            <Summary s={s} />
            <TrialDetails s={s} />
          </>
        )}
        <SingleExport row={s} revision={expansion?.revision} />{" "}
        <Button variant="danger" onClick={() => remove(s.sessionId)}>
          <Trash2 />
          {t("删除记录")}
        </Button>
      </details>
    );
  });
}
export function Trends({ rows }: { rows: Session[] }) {
  const eligible = trends(rows);
  if (!eligible.length) return null;
  return (
    <section className="panel stack">
      <h2>{t("正确率趋势")}</h2>
      {eligible.map((group) => {
        const s = group[0],
          p = s.protocol;
        return (
          <div key={s.sessionId}>
            <h3>
              {modes[p.mode]} · {p.difficulty} {t("音分 · 音量")} {s.volume}% · {p.minHz}–{p.maxHz}{" "}
              Hz · v{p.protocolVersion}
            </h3>
            <ol>
              {group
                .slice(0, 5)
                .reverse()
                .map((item) => (
                  <li className="trend" key={item.sessionId}>
                    <span>{timestamp(item.startedAt)}</span>
                    <meter aria-label={t("正确率")} value={item.summary.accuracy ?? 0} />
                    <span>
                      {percent(item.summary.accuracy)}（{item.summary.correct}/
                      {item.summary.answered}）
                    </span>
                  </li>
                ))}
            </ol>
          </div>
        );
      })}
      <small>
        {t("仅比较条件相同的完整训练，每组最多显示最近 5 次。设备和环境差异可能影响结果。")}
      </small>
    </section>
  );
}
// Keep only filters and expanded row IDs in memory. Never cache a record snapshot.
const emptyFilters = {
  module: "",
  mode: "",
  level: "",
  date: "",
  end: "",
  policy: "",
  status: "",
  id: "",
};
export function useHistoryView() {
  // A filter change retires a pending download even when the same rows match
  // or two batched changes restore the original values.
  const [{ filters, revision }, update] = useState({ filters: emptyFilters, revision: 0 });
  function setFilters(next: typeof emptyFilters) {
    update((previous) =>
      equivalent(previous.filters, next, true)
        ? previous
        : { filters: next, revision: previous.revision + 1 },
    );
  }
  const [open, setOpen] = useState<ReadonlySet<string>>(() => new Set());
  const { sessions, historyWarning } = useData();
  useEffect(() => {
    if (!open.size || historyWarning === "pending") return;
    const available = new Set(sessions.map((s) => s.sessionId));
    const keep = [...open].filter((id) => available.has(id));
    if (keep.length !== open.size) setOpen(new Set(keep));
  }, [sessions, historyWarning, open]);
  const expansion: Expansion = {
    revision,
    open,
    toggle(id, expanded) {
      setOpen((previous) => {
        if (previous.has(id) === expanded) return previous;
        const next = new Set(previous);
        if (expanded) next.add(id);
        else next.delete(id);
        return next;
      });
    },
  };
  return { filters, setFilters, expansion };
}

export function History({ filters, setFilters, expansion }: ReturnType<typeof useHistoryView>) {
  const { sessions: all, download, exchanged, exchangeError, historyWarning } = useData();
  const { module, mode, level, date, end, policy, status, id } = filters;
  const protocols = new Set(all.map((s) => s.protocol.protocolId));
  const { kind, rows } = historySelection(
    all,
    date,
    end,
    (s) =>
      (!mode || s.protocol.mode === mode) &&
      (!module || module === s.module) &&
      (!level ||
        (s.module === "direction"
          ? String(s.protocol.difficulty)
          : s.protocol.config.kind === "matching"
            ? String(s.protocol.config.tolerance)
            : s.protocol.config.motion) === level) &&
      (!id || id === s.protocol.protocolId) &&
      (!status || s.status === status) &&
      (!policy || policy === s.protocol.feedback),
  );
  const invalidDate = kind === "invalid-range";
  const directionRows = rows.filter((s) => s.module === "direction");
  return (
    <div className="stack history">
      <div className="line">
        <h1>{t("训练记录")}</h1>
        <Button variant="outline" onClick={download}>
          <Download />
          {t("导出 JSON")}
        </Button>
      </div>
      <div className="record-scopes">
        <small>
          {tr(
            "导出 JSON 包括全部可读取的 Web 训练记录，不受筛选影响，不含跨平台归档。",
            "JSON backs up all readable Web sessions regardless of filters. Shared archives are excluded.",
          )}{" "}
          {local.scope}
        </small>
        <LocalLink />
      </div>
      <section className="panel">
        <h2>{tr("筛选 Web 记录", "Filter Web sessions")}</h2>
        <div className="filters">
          <label>
            <span>{t("模块")}</span>
            <select
              aria-label={t("模块")}
              value={module}
              onChange={(e) => setFilters({ ...filters, module: e.target.value })}
            >
              <option value="">{t("全部模块")}</option>
              <option value="control">{modules.control}</option>
              <option value="matching">{modules.matching}</option>
              <option value="direction">{t("音高辨别")}</option>
            </select>
          </label>
          <label>
            <span>{tr("模式", "Mode")}</span>
            <select
              aria-label={tr("模式", "Mode")}
              value={mode}
              onChange={(e) => setFilters({ ...filters, mode: e.target.value })}
            >
              <option value="">{t("全部模式")}</option>
              <option value="practice">{t("练习")}</option>
              <option value="assessment">{t("测评")}</option>
            </select>
          </label>
          <label>
            <span>{t("难度")}</span>
            <select
              aria-label={t("难度")}
              value={level}
              onChange={(e) => setFilters({ ...filters, level: e.target.value })}
            >
              <option value="">{t("全部难度")}</option>
              {Object.entries(movements).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
              {levels.map((l) => (
                <option key={l} value={l}>
                  {l} {t("音分")}
                </option>
              ))}
            </select>
          </label>
          <label>
            <span>{tr("起始日期", "From date")}</span>
            <input
              aria-label={tr("起始日期", "From date")}
              aria-invalid={invalidDate || undefined}
              aria-describedby={invalidDate ? "history-date-error" : undefined}
              type="date"
              value={date}
              onChange={(e) => setFilters({ ...filters, date: e.target.value })}
            />
          </label>
          <label>
            <span>{tr("结束日期", "To date")}</span>
            <input
              aria-label={tr("结束日期", "To date")}
              aria-invalid={invalidDate || undefined}
              aria-describedby={invalidDate ? "history-date-error" : undefined}
              type="date"
              value={end}
              onChange={(e) => setFilters({ ...filters, end: e.target.value })}
            />
          </label>
          <label>
            <span>{tr("反馈", "Feedback")}</span>
            <select
              aria-label={tr("反馈", "Feedback")}
              value={policy}
              onChange={(e) => setFilters({ ...filters, policy: e.target.value })}
            >
              <option value="">{tr("全部反馈", "All feedback")}</option>
              {Object.entries({
                ...feedback,
                immediate: tr("即时反馈", "Immediate"),
                final: tr("最终反馈", "Final"),
              }).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
          <label>
            <span>{tr("状态", "Status")}</span>
            <select
              aria-label={tr("状态", "Status")}
              value={status}
              onChange={(e) => setFilters({ ...filters, status: e.target.value })}
            >
              <option value="">{tr("全部状态", "All statuses")}</option>
              {Object.entries(statuses).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
          <label>
            <span>{tr("协议", "Protocol")}</span>
            <select
              aria-label={tr("协议", "Protocol")}
              value={id}
              onChange={(e) => setFilters({ ...filters, id: e.target.value })}
            >
              <option value="">{tr("全部协议", "All protocols")}</option>
              {id && !protocols.has(id) && (
                <option value={id}>
                  {id} · {historyWarning ? tr("待核实", "Unverified") : tr("无记录", "No records")}
                </option>
              )}
              {Array.from(protocols).map((k) => (
                <option key={k} value={k}>
                  {k} v1
                </option>
              ))}
            </select>
          </label>
          <Button variant="ghost" onClick={() => setFilters(emptyFilters)}>
            {t("重置筛选")}
          </Button>
        </div>
        {invalidDate && (
          <p id="history-date-error" role="status">
            {tr("起始日期不能晚于结束日期。", "From date must not be after To date.")}
          </p>
        )}
        <Export rows={rows} revision={expansion.revision} />
        {historyWarning ? null : kind === "no-match" ? (
          <p className="empty" role="status">
            {tr("没有符合当前筛选的训练记录。", "No sessions match the selected filters.")}
          </p>
        ) : kind === "empty" && exchanged?.length ? (
          <p>{tr("暂无匹配的 Web 训练记录。", "No matching Web sessions.")}</p>
        ) : !invalidDate ? (
          <Records rows={rows} expansion={expansion} />
        ) : null}
      </section>
      {exchangeError && (
        <p role="alert">
          {tr(
            "跨平台记录冲突或无法读取，原记录已保留。",
            "Shared records conflict or cannot be read. Original records are preserved.",
          )}
        </p>
      )}
      {!!exchanged?.length && (
        <section className="panel stack">
          <h2>{tr("跨平台 · 音高辨别", "Shared Pitch Direction")}</h2>
          <small>
            {tr(
              "单独保存，不计入上方筛选、Web 导出或趋势。",
              "Stored separately from Web filters, exports and trends.",
            )}
          </small>
          {[...exchanged]
            .sort((a, b) => b.completedAt - a.completedAt)
            .map((s) => (
              <div className="line" key={s.id}>
                <span>
                  <strong>
                    {s.kind === "web-trials"
                      ? tr("Web · 含逐题记录", "Web · Full trials")
                      : tr("Apple · 仅成绩摘要", "Apple · Summary only")}
                  </strong>
                  <small>
                    {timestamp(new Date(s.completedAt).toISOString())} · {modes[s.mode]} · {s.level}{" "}
                    {t("音分")}
                  </small>
                </span>
                <strong className="whitespace-nowrap">
                  {s.correct} / {s.total}
                </strong>
              </div>
            ))}
        </section>
      )}
      <AssessmentEvidence rows={directionRows} />
      <Trends rows={directionRows} />
      <VocalTrends rows={rows} />
    </div>
  );
}
