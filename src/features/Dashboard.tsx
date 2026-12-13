import {
  CalendarDays,
  Play,
  ArrowRight,
  ChartNoAxesColumn,
  CircleCheck,
  Clock3,
  Lightbulb,
} from "lucide-react";
import { Link } from "react-router";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { recommend } from "../domain/training/analytics";

import { percent } from "../i18n/zh";
import { Records, Trends } from "./History";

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
  const { sessions, settings } = useData();
  const complete = sessions.filter((s) => s.status === "completed");
  const recent = complete.find((s) => s.protocol.mode === "assessment");
  const { practice, last, next, advanced } = recommend(complete, settings.target);
  const total = Math.floor(sessions.reduce((sum, s) => sum + s.durationMs, 0) / 1000);
  return (
    <div className="dashboard">
      <div className="line">
        <h1>训练概览</h1>
        <span className="date flex gap-2 items-center">
          <CalendarDays size={19} />
          {new Date().toLocaleDateString("zh-CN", { dateStyle: "long" })}
        </span>
      </div>
      <div className="features">
        <section className="feature lavender">
          <Wave />
          <h2>音高辨别</h2>
          <p>听两个音，判断第二个音更高还是更低。</p>
          <Button asChild>
            <Link to="/direction">
              <Play fill="currentColor" />
              开始训练
            </Link>
          </Button>
        </section>
        <section className="feature mint">
          <img alt="" src="/keys.webp" />
          <h2>音符探索</h2>
          <p>
            认识音符、熟悉音高，
            <br />
            在琴键上自由探索。
          </p>
          <Button variant="outline" asChild>
            <Link to="/explorer">
              打开琴键 <ArrowRight />
            </Link>
          </Button>
        </section>
      </div>
      <h2 className="section-title">训练数据</h2>
      <section className="stats panel">
        <div>
          <i>
            <CircleCheck />
          </i>
          <div>
            已完成训练
            <strong>
              {complete.length} <span>次</span>
            </strong>
          </div>
        </div>
        <div>
          <i>
            <Clock3 />
          </i>
          <div>
            累计训练时长
            <strong>
              {total > 0 && total < 60 ? total : Math.floor(total / 60)}{" "}
              <span>{total > 0 && total < 60 ? "秒" : "分钟"}</span>
            </strong>
          </div>
        </div>
        <div>
          <i>
            <ChartNoAxesColumn />
          </i>
          <div>
            最近测评
            <strong>
              {percent(recent?.summary.accuracy ?? null)}{" "}
              {recent && (
                <span>
                  {recent.protocol.difficulty} 音分 · {recent.summary.correct}/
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
            <h2>最近训练</h2>
            <Link className="text-link" to="/history">
              查看全部 <ArrowRight />
            </Link>
          </div>
          <Records rows={sessions.slice(0, 3)} />
        </section>
        <section className="panel advice">
          <h2 className="flex items-center gap-3">
            <Lightbulb />
            今日建议
          </h2>
          {last ? (
            <p>
              上次练习了 {last.protocol.difficulty} 音分，答对 {last.summary.correct}/
              {last.summary.answered} 题。
              {advanced ? "最近两次同条件练习都达到了目标。" : "先让每一组的表现稳定下来。"}
              建议下一组练习 {next} 音分。
              <small>依据设置中的练习目标（{settings.target}%）推荐，仅供学习参考。</small>
            </p>
          ) : (
            <p>
              初次练习，建议先从相差一个八度（1200
              音分）的两个音开始。听一听第二个音是往上走还是往下走，熟悉后再缩小音高差。
            </p>
          )}
          <Link className="text-link" to={`/direction?level=${next}`}>
            开始音高辨别训练 <ArrowRight />
          </Link>
        </section>
      </div>
      <Trends rows={sessions} />
      {last && !sessions.slice(0, 3).includes(last) && (
        <section className="panel">
          <h2>最近练习</h2>
          <Records rows={practice.slice(0, 2)} />
        </section>
      )}
    </div>
  );
}
