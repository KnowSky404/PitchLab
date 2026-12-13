import { ClipboardList, Trash2, Download, ChevronDown } from "lucide-react";
import { useState } from "react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { trends } from "../domain/training/analytics";
import type { Session } from "../domain/training/session";
import { levels } from "../domain/training/protocol";
import { answers, day, duration, modes, percent, reasons, statuses, timestamp } from "../i18n/zh";

export function Summary({ s }: { s: Session }) {
  const a = s.summary;
  return (
    <div className="summary">
      <span>
        正确率 <b>{percent(a.accuracy)}</b>
      </span>
      <span>
        答对 {a.correct} / {a.answered}
      </span>
      <span>
        有效 {a.valid} · 无效 {a.invalid} · 缺答 {a.omissions}
      </span>
      <span>用时 {duration(s.durationMs)}</span>
      <span>平均反应 {a.meanMs === null ? "—" : `${Math.round(a.meanMs)} ms`}</span>
      <span>反应中位数 {a.medianMs === null ? "—" : `${Math.round(a.medianMs)} ms`}</span>
    </div>
  );
}
export function Records({ rows }: { rows: Session[] }) {
  const { remove } = useData();
  if (!rows.length)
    return (
      <div className="empty">
        <ClipboardList size={42} />
        暂无训练记录
      </div>
    );
  return rows.map((s) => {
    const p = s.protocol;
    return (
      <details key={s.sessionId}>
        <summary>
          <span>
            <strong>
              音高辨别 · {modes[p.mode]} · {p.difficulty} 音分
            </strong>
            <small>
              {timestamp(s.startedAt)} · {statuses[s.status]}
            </small>
          </span>
          <b className="ml-auto">{percent(s.summary.accuracy)}</b>
          <ChevronDown size={18} />
        </summary>
        <Summary s={s} />
        {s.volumeChange && <p>音量调整为 {s.volumeChange.to}%，训练已中止。</p>}
        <p className="metadata">
          {p.protocolId} v{p.protocolVersion} · {p.trialCount} 题 · {p.minHz}–{p.maxHz} Hz · A4 ={" "}
          {p.tuningHz} Hz · 正弦波 {p.durationMs} ms · 间隔 {p.gapMs} ms · 固定增益{" "}
          {s.gain.toFixed(4)} · 音量 {s.volume}% ·{" "}
          {p.replay ? "可重播，立即反馈" : "不可重播，结束反馈"}
        </p>
        <div className="overflow-x-auto">
          <table>
            <caption>逐题记录</caption>
            <thead>
              <tr>
                {["题号", "频率 (Hz)", "音分", "回答", "结果", "反应 (ms)", "重播"].map((h) => (
                  <th key={h}>{h}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {s.trials.map((t) => (
                <tr key={t.trialId}>
                  <td>{t.order}</td>
                  <td>
                    {t.firstHz.toFixed(2)} → {t.secondHz.toFixed(2)}
                  </td>
                  <td>{t.signedCents}</td>
                  <td>{t.response ? answers[t.response] : "—"}</td>
                  <td>
                    {t.reason
                      ? reasons[t.reason]
                      : t.correct === null
                        ? "缺答"
                        : t.correct
                          ? "正确"
                          : "错误"}
                  </td>
                  <td>{t.responseTimeMs === null ? "—" : Math.round(t.responseTimeMs)}</td>
                  <td>{t.replayCount}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <Button variant="danger" onClick={() => remove(s.sessionId)}>
          <Trash2 />
          删除记录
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
      <h2>正确率趋势</h2>
      {eligible.map((group) => {
        const s = group[0],
          p = s.protocol;
        return (
          <div key={s.sessionId}>
            <h3>
              {modes[p.mode]} · {p.difficulty} 音分 · 音量 {s.volume}% · {p.minHz}–{p.maxHz} Hz · v
              {p.protocolVersion}
            </h3>
            <ol>
              {group
                .slice(0, 5)
                .reverse()
                .map((item) => (
                  <li className="trend" key={item.sessionId}>
                    <span>{timestamp(item.startedAt)}</span>
                    <meter aria-label="正确率" value={item.summary.accuracy ?? 0} />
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
      <small>仅比较条件相同的完整训练，每组最多显示最近 5 次。设备和环境差异可能影响结果。</small>
    </section>
  );
}
export function History() {
  const { sessions, download } = useData();
  const [mode, setMode] = useState(""),
    [level, setLevel] = useState(""),
    [date, setDate] = useState(""),
    [module, setModule] = useState("");
  const rows = sessions.filter(
    (s) =>
      (!mode || s.protocol.mode === mode) &&
      (!module || module === s.module) &&
      (!level || String(s.protocol.difficulty) === level) &&
      (!date || day(s.startedAt) === date),
  );
  return (
    <div className="stack">
      <div className="line">
        <h1>训练记录</h1>
        <Button variant="outline" onClick={download}>
          <Download />
          导出 JSON
        </Button>
      </div>
      <section className="panel">
        <div className="filters">
          <select aria-label="模块" value={module} onChange={(e) => setModule(e.target.value)}>
            <option value="">全部模块</option>
            <option value="direction">音高辨别</option>
          </select>
          <select aria-label="模式" value={mode} onChange={(e) => setMode(e.target.value)}>
            <option value="">全部模式</option>
            <option value="practice">练习</option>
            <option value="assessment">测评</option>
          </select>
          <select aria-label="难度" value={level} onChange={(e) => setLevel(e.target.value)}>
            <option value="">全部难度</option>
            {levels.map((l) => (
              <option key={l} value={l}>
                {l} 音分
              </option>
            ))}
          </select>
          <input
            aria-label="日期"
            type="date"
            value={date}
            onChange={(e) => setDate(e.target.value)}
          />
          <Button
            variant="ghost"
            onClick={() => {
              setMode("");
              setModule("");
              setLevel("");
              setDate("");
            }}
          >
            重置筛选
          </Button>
        </div>
        <Records rows={rows} />
      </section>
      <Trends rows={rows} />
    </div>
  );
}
