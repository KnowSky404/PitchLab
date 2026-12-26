import { assessmentEvidence } from "../domain/training/evidence";
import type { Session } from "../domain/training/session";
import { t, tr } from "../i18n/locale";

function percentage(value: number) {
  return `${(value * 100).toFixed(1)}%`;
}

export function AssessmentEvidence({ rows }: { rows: Session[] }) {
  const groups = assessmentEvidence(rows);
  if (!groups.length) return null;
  return (
    <section className="panel stack" aria-labelledby="direction-evidence">
      <div>
        <h2 id="direction-evidence">
          {tr("音高辨别 · 固定难度测评", "Pitch Direction · Fixed-level assessments")}
        </h2>
        <p>
          {tr(
            "按条件汇总筛选范围内的全部完整测评。两选一随机猜对的概率为 50%。",
            "All selected completed assessments, grouped by condition. Random guessing gives 50%.",
          )}
        </p>
      </div>
      {groups.map((g) => (
        <div key={g.key} className="wrap-anywhere">
          <h3>
            {g.protocol.difficulty} {t("音分 · 音量")} {g.volume}% · {g.protocol.minHz}–
            {g.protocol.maxHz} Hz · {tr("固定增益", "Fixed gain")} {g.gain.toFixed(4)} · v1
          </h3>
          <p>
            {tr("完整测评", "Completed sessions")} {g.completed} · {t("正确率")}{" "}
            <strong>{percentage(g.accuracy)}</strong> ({g.correct}/{g.answered})
          </p>
          <p>
            {tr("95% Wilson 区间", "95% Wilson interval")} {percentage(g.interval.low)}–
            {percentage(g.interval.high)}
          </p>
          {g.unfinished > 0 && (
            <small>
              {tr("未完成测评（不计分）", "Unfinished sessions (excluded)")} {g.unfinished} ·{" "}
              {t("已作答")} {g.partialAnswers} {t("· 缺答")} {g.omissions} {t("· 无效")} {g.invalid}
              {" · "}
              {tr("无效题可能同时计入缺答。", "Invalid trials can also count as missing.")}
            </small>
          )}
        </div>
      ))}
      <small>
        {tr(
          "区间假设每题独立且答对概率不变。题目配比、重复练习、设备差异或中途退出会影响估计。仅供描述，不能据此判断进步或听辨阈值。",
          "Intervals assume independent answers with a constant success probability. Balanced questions, repeated practice, device differences and early exits can affect this estimate. These results cannot establish progress or a hearing threshold.",
        )}
      </small>
    </section>
  );
}
