import { compare } from "../i18n/comparison";
import { t, tr, locale } from "../i18n/locale";
import { roundedSeconds } from "../i18n/zh";
import {
  CalendarDays,
  Play,
  ArrowRight,
  ChartNoAxesColumn,
  CircleCheck,
  Clock3,
  Lightbulb,
  Headphones,
  Mic,
  Drum,
  ChevronRight,
} from "lucide-react";
import { Link } from "react-router";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { recommend } from "../domain/training/analytics";

import { VocalTrends, sessionPercent } from "./Analysis";
import { modules } from "../i18n/vocal";
import { Records, Trends } from "./History";
import { SoundCheck } from "./SoundCheck";

const paths = [
  {
    icon: Headphones,
    title: tr("听音高", "Listen"),
    hint: tr(
      "先找参考音，再比较两个音隔多远。",
      "Find a reference tone, then compare pitch distances.",
    ),
    links: [
      ["/explorer", t("打开琴键")],
      ["/distance", t("音高跨度练习")],
      ["/notes", t("参考音辨音")],
      ["/intervals", t("音程辨认练习")],
      ["/compare", compare.open],
      ["/adaptive", t("自适应音高练习")],
    ],
  },
  {
    icon: Mic,
    title: tr("轻声哼唱", "Hum along"),
    hint: tr("想练发声时，再主动开启麦克风。", "Turn on the mic only when you’re ready to sing."),
    links: [
      ["/monitor", tr("查看哼唱音高", "Check your pitch")],
      ["/control", tr("练习滑音与保持", "Glide or hold a tone")],
      ["/matching", tr("跟唱一个音", "Match a tone")],
    ],
  },
  {
    icon: Drum,
    title: tr("听节奏", "Feel the beat"),
    hint: tr(
      "听拍子是否均匀，再比较两段节奏。",
      "Listen for even beats, then compare two rhythms.",
    ),
    links: [
      ["/beat", t("节拍练习")],
      ["/patterns", t("节奏对比练习")],
    ],
  },
] as const;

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
export function Dashboard() {
  const { sessions: all, settings } = useData();
  const sessions = all.filter((s) => s.module === "direction");
  const complete = sessions.filter((s) => s.status === "completed");
  const recent = all.find((s) => s.status === "completed" && s.protocol.mode === "assessment");
  const { practice, last, next, advanced, goalMet } = recommend(complete, settings.target);
  const totalMs = all.reduce((sum, s) => sum + s.durationMs, 0);
  const seconds = roundedSeconds(totalMs);
  return (
    <div className="dashboard">
      <div className="line">
        <h1>{t("训练概览")}</h1>
        <span className="date flex gap-2 items-center">
          <CalendarDays size={19} />
          {new Date().toLocaleDateString(locale, { dateStyle: "long" })}
        </span>
      </div>
      <div className="features">
        <section className="feature lavender">
          <Wave />
          <strong>{tr("建议先练 · 10 题", "Try first · 10 questions")}</strong>
          <h2>{t("音高辨别")}</h2>
          <p>{t("听两个音，判断第二个音更高还是更低。")}</p>
          <Button asChild>
            <Link to="/direction">
              <Play fill="currentColor" />
              {t("开始训练")}
            </Link>
          </Button>
        </section>
        <SoundCheck volume={settings.volume} />
      </div>
      <div className="practice-paths panel">
        {paths.map(({ icon: Icon, title, hint, links }) => (
          <section key={title} aria-label={title}>
            <h2 className="flex items-center gap-2">
              <Icon />
              {title}
            </h2>
            <p>{hint}</p>
            <div className="path-links">
              {links.map(([to, label]) => (
                <Link key={to} to={to}>
                  {label}
                  <ChevronRight size={17} />
                </Link>
              ))}
            </div>
          </section>
        ))}
      </div>
      <h2 className="section-title">{t("训练数据")}</h2>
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
              {recent ? sessionPercent(recent) : "—"}{" "}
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
          <Records rows={all.slice(0, 3)} />
        </section>
        <section className="panel advice">
          <h2 className="flex items-center gap-3">
            <Lightbulb />
            {t("今日建议")}
          </h2>
          {last ? (
            <p>
              {t("上次练习了")} {last.protocol.difficulty} {t("音分，答对")} {last.summary.correct}/
              {last.summary.answered} {t("题。")}
              {goalMet ? t("最近两次同条件练习都达到了目标。") : t("先让每一组的表现稳定下来。")}
              {goalMet && !advanced ? t("已是最难的预设，建议继续练习") : t("建议下一组练习")}{" "}
              {next} {t("音分。")}
              <small>
                {t("依据设置中的练习目标（")}
                {settings.target}
                {t("%）推荐，仅供学习参考。")}
              </small>
            </p>
          ) : (
            <p>
              {t(
                "初次练习，建议先从相差一个八度（1200 音分）的两个音开始。听一听第二个音是往上走还是往下走，熟悉后再缩小音高差。",
              )}
            </p>
          )}
          <Link className="text-link" to={`/direction?level=${next}`}>
            {t("开始音高辨别训练")} <ArrowRight />
          </Link>
        </section>
      </div>
      <Trends rows={sessions} />
      <VocalTrends rows={all} overview />
      {last && !all.slice(0, 3).includes(last) && (
        <section className="panel">
          <h2>{t("最近练习")}</h2>
          <Records rows={practice.slice(0, 2)} />
        </section>
      )}
    </div>
  );
}
