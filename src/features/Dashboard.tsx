import { useRef } from "react";
import { t, tr, locale } from "../i18n/locale";
import { roundedSeconds } from "../i18n/zh";
import {
  CalendarDays,
  Play,
  ArrowRight,
  ChartNoAxesColumn,
  CircleCheck,
  Clock3,
} from "lucide-react";
import { Link } from "react-router";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { recommend } from "../domain/training/analytics";

import { VocalTrends, sessionPercent } from "./Analysis";
import { modules } from "../i18n/vocal";
import { Records, Trends } from "./History";
import { SoundCheck } from "./SoundCheck";
import { PracticeAdvice } from "./PracticeAdvice";

const lines = Array.from({ length: 24 }, (_, i) => i);
function Wave() {
  return (
    <svg
      aria-hidden="true"
      className="wave"
      viewBox="0 0 600 250"
      preserveAspectRatio="none"
      fill="none"
    >
      <defs>
        <linearGradient id="ink">
          <stop stopColor="#a264fb" stopOpacity=".15" />
          <stop offset=".5" stopColor="#863ef7" />
          <stop offset="1" stopColor="#b764ff" stopOpacity=".6" />
        </linearGradient>
        <pattern id="dots" width="14" height="14" patternUnits="userSpaceOnUse">
          <circle r="1.25" cx="6" cy="6" fill="#ac72f9" opacity=".34" />
        </pattern>
      </defs>
      <path fill="url(#dots)" d="M285 19h170v70H285zM445 178h155v80H445z" />
      {lines.map((i) => (
        <path
          key={i}
          stroke="url(#ink)"
          strokeWidth="1.1"
          d={`M85 271 C185 ${166 + i * 7} 190 ${299 - i * 4} 268 ${212 - i * 2} S364 ${-46 + i * 14} 464 ${87 + i * 4} S541 ${204 - i * 11} 650 ${133 - i * 7}`}
        />
      ))}
      {[
        [485, 34, 16],
        [506, 50, 8],
        [526, 164, 10],
        [339, 220, 11],
      ].map(([x, y, r]) => (
        <path
          key={x}
          transform={`translate(${x} ${y}) scale(${r / 10})`}
          fill="white"
          d="M0 -11 Q1 0 10 0 Q1 0 0 11 Q-1 0 -10 0 Q-1 0 0 -11"
        />
      ))}
    </svg>
  );
}
export function Dashboard({ quickStart }: { quickStart: (keyboard: boolean) => void }) {
  const { settings } = useData();
  return (
    <div className="dashboard">
      <div className="line">
        <h1>{tr("今日练习", "Today")}</h1>
        <span className="date flex gap-2 items-center">
          <CalendarDays size={19} />
          {new Date().toLocaleDateString(locale, { dateStyle: "long" })}
        </span>
      </div>
      <div className="features">
        <section className="feature lavender">
          <Wave />

          <h2>{t("音高辨别")}</h2>
          <p>{t("听两个音，判断第二个音更高还是更低。")}</p>
          <div id="practice-conditions" className="conditions">
            <span>{tr("10 题", "10 trials")}</span>
            <span>
              {settings.difficulty} {t("音分")}
            </span>
            <span>
              {t("音量")} {settings.volume}%
            </span>
          </div>
          <small id="practice-note">
            {tr(
              "练习自动存于本机。请先调低音量，离开、切换标签或调音量会结束本组。",
              "Practice saves locally. Start quietly. Leaving, switching tabs or changing volume ends the round.",
            )}
          </small>
          <div className="practice-actions">
            <Button
              type="button"
              data-quick-start=""
              aria-describedby="practice-conditions practice-note"
              onKeyDown={(event) => {
                if (event.repeat && (event.key === "Enter" || event.key === " "))
                  event.preventDefault();
              }}
              onClick={(event) => {
                if (event.detail < 2) quickStart(event.detail === 0);
              }}
            >
              <Play aria-hidden="true" fill="currentColor" />
              {tr("开始并播放", "Play practice")}
            </Button>
            <Link className="text-link" to="/direction">
              {tr("模式与难度", "Training setup")} <ArrowRight aria-hidden="true" />
            </Link>
          </div>
        </section>
        <SoundCheck volume={settings.volume} />
      </div>
      <h2 className="section-title">{t("训练数据")}</h2>
      <TrainingData />
    </div>
  );
}

function TrainingData() {
  const { sessions: all, settings, historyWarning } = useData();
  const sessions = all.filter((s) => s.module === "direction");
  const complete = sessions.filter((s) => s.status === "completed");
  const recent = all.find((s) => s.status === "completed" && s.protocol.mode === "assessment");
  const latest = useRef<HTMLDetailsElement>(null);
  const recentRows = all.slice(0, 3);
  const target = recent ? { sessionId: recent.sessionId, ref: latest } : undefined;
  const recommendation = recommend(complete, settings.target);
  const advice = (
    <PracticeAdvice
      recommendation={recommendation}
      historyWarning={historyWarning}
      target={settings.target}
    />
  );
  if (historyWarning)
    return (
      <>
        <p aria-live="polite">
          {historyWarning === "pending"
            ? tr("正在刷新训练数据…", "Refreshing training history…")
            : tr(
                "训练数据未核实，已暂时隐藏。请重新加载页面。",
                "Training history is hidden until verified. Reload the page.",
              )}
        </p>
        {advice}
      </>
    );
  const totalMs = all.reduce((sum, s) => sum + s.durationMs, 0);
  const seconds = roundedSeconds(totalMs);
  return (
    <>
      <section className="stats panel">
        <div>
          <i>
            <CircleCheck />
          </i>
          <div>
            {t("已完成训练")}
            <strong>
              {all.filter((s) => s.status === "completed").length} <span>{t("次")}</span>
            </strong>
          </div>
        </div>
        <div>
          <i>
            <Clock3 />
          </i>
          <div>
            {t("累计训练时长")}
            <strong>
              {seconds < 60 ? (
                <>
                  {seconds} <span>{t("秒")}</span>
                </>
              ) : (
                <>
                  <span>{t("约")}</span> {Math.round(totalMs / 60000)} <span>{t("分钟")}</span>
                </>
              )}
            </strong>
          </div>
        </div>
        <div>
          <i>
            <ChartNoAxesColumn />
          </i>
          <div>
            {t("最近测评")}
            <strong>
              <b className="record-score">{recent ? sessionPercent(recent) : "—"}</b>{" "}
              {recent && recent.module !== "direction" && (
                <span>
                  {modules[recent.module]} · {recent.summary.successful}/{recent.summary.measurable}
                </span>
              )}
              {recent?.module === "direction" && (
                <span>
                  {recent.protocol.difficulty} {t("音分 ·")} {recent.summary.correct}/
                  {recent.summary.answered}
                </span>
              )}
            </strong>
            {recent && (
              <button
                type="button"
                className="text-link review-assessment"
                onClick={() => {
                  const details = latest.current;
                  if (!details) return;
                  details.open = true;
                  const summary = details.querySelector("summary");
                  summary?.focus({ preventScroll: true });
                  summary?.scrollIntoView({ block: "start" });
                }}
              >
                {tr("查看测评", "Review assessment")}
              </button>
            )}
          </div>
        </div>
      </section>
      <div className="lower">
        <section className="panel">
          <div className="line">
            <h2>{t("最近训练")}</h2>
            <Link className="text-link" to="/history">
              {t("查看全部")} <ArrowRight />
            </Link>
          </div>
          <Records rows={recentRows} target={target} />
        </section>
        {advice}
      </div>
      {recent && !recentRows.includes(recent) && (
        <section className="panel">
          <h2>{tr("最近一次完整测评", "Latest completed assessment")}</h2>
          <Records rows={[recent]} target={target} />
        </section>
      )}
      <Trends rows={sessions} />
      <VocalTrends rows={all} overview />
    </>
  );
}
