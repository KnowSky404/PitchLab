import { t, tr, english } from "../i18n/locale";
import {
  ArrowUp,
  ArrowDown,
  Play,
  RotateCcw,
  Headphones,
  CircleCheck,
  CircleX,
  Square,
} from "lucide-react";
import {
  useState,
  useRef,
  useEffect,
  useLayoutEffect,
  useImperativeHandle,
  useReducer,
  type Ref,
} from "react";
import { Link, useSearchParams } from "react-router";
import {
  protocol,
  direction,
  difficulty,
  levels,
  type Mode,
  type Answer,
} from "../domain/training/protocol";
import { Training, type Trial } from "../domain/training/session";
import { useData } from "../app/data";
import { audio } from "../audio/engine";
import { Button } from "../components/Button";
import { modes, audioError, answers, statuses } from "../i18n/zh";
import { Summary, TrialDetails, ResponseTiming } from "./History";

function feedback(trial: Trial, last = false, notice?: Ref<HTMLDivElement>) {
  return (
    <div className="feedback" role="status" ref={notice} tabIndex={notice ? -1 : undefined}>
      {last && <h3>{t("最后一题")}</h3>}
      <strong className={trial.correct ? "success" : "wrong"}>
        {trial.correct ? <CircleCheck /> : <CircleX />}
        {trial.correct ? t("回答正确") : t("回答错误")}
      </strong>
      {t("第二个音")}
      {answers[direction(trial)]}（{trial.signedCents > 0 ? "+" : ""}
      {trial.signedCents} {t("音分）")}
      <small>
        {trial.firstHz.toFixed(2)} Hz → {trial.secondHz.toFixed(2)} {t("Hz · 频率越高，音越高。")}
      </small>
    </div>
  );
}
// Move focus once when the answer controls disappear, never on a later save update.
function focusResult(heading: HTMLHeadingElement | null) {
  if (document.hasFocus() && document.activeElement === document.body) heading?.focus();
}
const random = () => crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32;
export function Direction({ quickStart }: { quickStart: Ref<(keyboard: boolean) => void> }) {
  const { settings, save, directionSave, dismissDirectionWarning } = useData();
  const [params] = useSearchParams();
  const [mode, setMode] = useState<Mode>("practice");
  const [level, setLevel] = useState(
    difficulty.safeParse(Number(params.get("level"))).data ?? settings.difficulty,
  );
  const [review, setReview] = useState(false);
  const [session, setSession] = useState<Training>();
  const [, refresh] = useReducer((n) => n + 1, 0);
  const question = useRef<HTMLHeadingElement>(null);
  const answerKey = useRef<HTMLButtonElement | null>(null);
  const notice = useRef<HTMLDivElement>(null);
  const active = useRef<Training | undefined>(undefined);
  const persist = useRef(save);
  persist.current = save;
  function sync(s: Training) {
    persist.current(s.snapshot());
    refresh();
  }
  useEffect(() => {
    function leave() {
      const s = active.current;
      if (!s || s.state === "finished") return;
      s.stop("abandoned");
      audio.stop();
      persist.current(s.snapshot());
      refresh();
    }
    function hidden() {
      if (document.hidden) leave();
    }
    window.addEventListener("pagehide", leave);
    document.addEventListener("visibilitychange", hidden);
    return () => {
      window.removeEventListener("pagehide", leave);
      document.removeEventListener("visibilitychange", hidden);
      leave();
    };
  }, []);
  useEffect(() => {
    if (session && session.volume !== settings.volume && session.state !== "finished") {
      session.changeVolume(settings.volume);
      audio.stop();
      persist.current(session.snapshot());
      refresh();
    }
  }, [settings.volume, session]);
  async function play(s: Training, keyboard: boolean) {
    const trial = s.play();
    if (!trial) return;
    sync(s);
    const result = await audio.play([trial.firstHz, trial.secondHz], s.volume, s.protocol);
    if (s.state !== "playing") return;
    if (result === "ended") {
      s.played();
      // The playback button disappeared. Resume before both choices unless focus moved.
      if (keyboard && document.hasFocus() && document.activeElement === document.body) {
        question.current?.focus();
      }
    } else s.stop(result === "error" ? "audio" : "cancelled");
    sync(s);
  }
  function start(keyboard: boolean) {
    if (document.hidden || (active.current && active.current.state !== "finished")) return;
    dismissDirectionWarning();
    setReview(false);
    window.scrollTo(0, 0);
    const s = new Training(
      protocol(mode, level),
      settings.volume,
      crypto.randomUUID?.() ??
        Array.from(crypto.getRandomValues(new Uint8Array(16)), (n) =>
          n.toString(16).padStart(2, "0"),
        ).join(""),
      random,
      {
        now: () => performance.now(),
        iso: () => new Date().toISOString(),
      },
    );
    active.current = s;
    setSession(s);
    void play(s, keyboard);
  }
  useImperativeHandle(quickStart, () => start);
  function answer(choice: Answer, keyboardSource: HTMLButtonElement | null) {
    if (session?.state !== "waiting") return;
    answerKey.current = keyboardSource;
    session.answer(choice);
    sync(session);
  }
  function cancel() {
    if (!session) return;
    session.stop(session.state === "playing" ? "cancelled" : "abandoned");
    audio.stop();
    sync(session);
  }
  const outcome = directionSave?.sessionId === session?.id ? directionSave : undefined;
  const p = session?.protocol;
  const phase = session?.state;
  const current = session?.current;
  const completed = phase === "finished" && session?.snapshot().status === "completed";
  const answered = phase === "feedback" || phase === "ready";
  useLayoutEffect(() => {
    // Repeated Enter on a held key must not start another pair or end the session.
    const source = answerKey.current;
    answerKey.current = null;
    if (phase === "finished") return; // The result heading owns final focus.
    if (!source || !notice.current || !document.hasFocus()) return;
    if (document.activeElement !== source && document.activeElement !== document.body) return;
    notice.current.focus({ preventScroll: true });
    notice.current.scrollIntoView({ block: "center" });
  }, [phase]);
  return (
    <div
      className="narrow stack direction"
      data-stage={!session ? "setup" : phase === "finished" ? "result" : "focus"}
    >
      <h1>{t("音高辨别")}</h1>
      {!session || !p ? (
        <section className="panel stack setup">
          <h2>{tr("第二个音更高还是更低？", "Second tone: higher or lower?")}</h2>
          <div className="toggle">
            {(["practice", "assessment"] as const).map((m) => (
              <button
                type="button"
                key={m}
                aria-pressed={mode === m}
                onClick={() => {
                  if (m === mode) return;
                  setMode(m);
                  setLevel(m === "assessment" ? 1200 : settings.difficulty);
                }}
              >
                {modes[m]}
                {t("模式")}
              </button>
            ))}
          </div>
          <p>
            {mode === "assessment"
              ? tr(
                  "20 题，每题听一次，结束后反馈。本机自动保存。",
                  "20 trials. One listen each. Final feedback. Auto-saved locally.",
                )
              : tr(
                  "10 题，可重播，立即反馈。本机自动保存。",
                  "10 trials. Replay and instant feedback. Auto-saved locally.",
                )}
          </p>
          <div>
            <div className="line">
              <h3 id="gap-title">{t("选择音高差")}</h3>
              {mode === "practice" && (
                <output
                  className="basis-[13em] font-semibold text-[var(--purple)] tabular-nums"
                  aria-atomic="true"
                >
                  {tr(
                    `${level} 音分 = ${level / 100} 个半音`,
                    `${level} cents = ${level / 100} ${level === 100 ? "semitone" : "semitones"}`,
                  )}
                </output>
              )}
            </div>
          </div>
          <fieldset
            className="levels min-w-0"
            aria-labelledby="gap-title"
            aria-describedby="gap-guide"
          >
            {levels.map((l) => (
              <button type="button" key={l} aria-pressed={level === l} onClick={() => setLevel(l)}>
                {l} <span>{t("音分")}</span>
              </button>
            ))}
          </fieldset>
          <small>
            {tr("先调低音量。", "Start quietly. ")}
            {t("当前音量")} {settings.volume}
            {t("%。切到后台、离开页面或更改音量将中止本组训练。")}
          </small>
          <Button onClick={(event) => start(event.detail === 0)}>
            <Play fill="currentColor" />
            {t("开始")}
            {modes[mode]}
          </Button>
          <div className="direction-guide">
            <p>{t("声音更响，音高不一定更高。只听高低，无需猜音名。")}</p>
            <p id="gap-guide" className="mt-2">
              {mode === "practice"
                ? t(
                    "音分越少，两个音越接近。十二平均律中，100 音分是一个半音。可先试 1200 音分（一个八度）。",
                  )
                : t("音分越少，两个音越接近。")}
            </p>
          </div>
        </section>
      ) : phase === "finished" ? (
        <section className="panel stack direction-result">
          <h2 ref={focusResult} tabIndex={-1} aria-describedby="direction-summary">
            {modes[p.mode]}
            {english ? " " : ""}
            {statuses[session.snapshot().status]}
          </h2>
          {current?.reason === "audio" && <div role="alert">{audioError}</div>}
          {completed ? (
            <>
              <div id="direction-summary">
                <Summary s={session.snapshot()} compact />
                <small className="result-conditions">
                  {p.difficulty} {t("音分")} · {t("音量")} {session.volume}% ·{" "}
                  {p.replay ? t("可重播，立即反馈") : t("不可重播，结束反馈")}
                </small>
              </div>
              <p aria-live="polite" aria-atomic="true">
                <span>
                  {!outcome
                    ? t("正在保存结果…")
                    : outcome.state === "failed"
                      ? t("训练结果未保存")
                      : t("训练结果已保存")}
                </span>
                {outcome?.state === "refresh-failed" && (
                  <small>{t("训练记录未能刷新。请重新加载页面查看已保存的结果。")}</small>
                )}
              </p>
              <div className="result-actions">
                <Button
                  onClick={(event) => {
                    if (event.detail < 2) start(event.detail === 0);
                  }}
                >
                  <RotateCcw aria-hidden="true" />
                  {p.replay
                    ? tr("再练一组", "Practice again")
                    : tr("再次测评", "Repeat assessment")}
                  {session.volume !== settings.volume && ` · ${t("音量")} ${settings.volume}%`}
                </Button>
                <Button
                  variant="outline"
                  aria-expanded={review}
                  aria-controls="round-review"
                  onClick={() => setReview(!review)}
                >
                  {tr("本组详情", "Review this round")}
                </Button>
              </div>
              <div id="round-review" hidden={!review}>
                {review && (
                  <>
                    <div className="round-times">
                      <ResponseTiming s={session.snapshot()} />
                    </div>
                    <TrialDetails s={session.snapshot()} />
                  </>
                )}
              </div>
              {p.replay && current && feedback(current, true)}
              {p.mode === "practice" && current && (
                <p>
                  {direction(current) === "higher"
                    ? t(
                        "想试试的话，在舒适范围内轻轻往上哼，只模仿方向，不用唱到原音，不舒服就停下。",
                      )
                    : t(
                        "想试试的话，在舒适范围内轻轻往下哼，只模仿方向，不用唱到原音，不舒服就停下。",
                      )}
                </p>
              )}
              {p.mode === "assessment" && (
                <p>
                  {t(
                    "两种选项随机猜对的概率为 50%。本次测评仅描述这 20 题的表现，不能确定听辨阈值。",
                  )}
                </p>
              )}
            </>
          ) : (
            <p id="direction-summary">
              {t("训练已停止。未作答的题目不会计为答错，本组不进入趋势统计。")}
            </p>
          )}
          <div className="result-actions">
            <Button
              variant={completed ? "ghost" : "primary"}
              onClick={() => {
                dismissDirectionWarning();
                setReview(false);
                setSession(undefined);
                window.scrollTo(0, 0);
              }}
            >
              {t("重新选择")}
            </Button>
            <Button asChild variant="ghost">
              <Link to="/history">{t("查看训练记录")}</Link>
            </Button>
          </div>
        </section>
      ) : (
        <section className="panel stack exercise">
          <div className="line">
            <strong>
              {modes[p.mode]} · {p.difficulty} {t("音分")}
            </strong>
            <span>
              {t("第")} {session.index} / {p.trialCount} {t("题")}
            </span>
          </div>
          <progress
            aria-label={t("作答进度")}
            value={session.snapshot().summary.answered}
            max={p.trialCount}
          />
          <div className="listen">
            <Headphones size={44} aria-hidden="true" />
            <h2 ref={question} tabIndex={-1}>
              {t("第二个音更高还是更低？")}
            </h2>
            <div aria-live="polite">
              {phase === "playing"
                ? t("正在播放，请仔细听…")
                : phase === "waiting"
                  ? t("播放完毕，请选择答案")
                  : t("已作答")}
            </div>
          </div>
          <div className="choices">
            {(["higher", "lower"] as const).map((choice) => (
              <Button
                key={choice}
                variant="outline"
                disabled={phase !== "waiting"}
                onClick={(event) => answer(choice, event.detail === 0 ? event.currentTarget : null)}
              >
                {choice === "higher" ? <ArrowUp /> : <ArrowDown />}
                {answers[choice]}
              </Button>
            ))}
          </div>
          <div className="response-space">
            {phase === "ready" && (
              <div className="feedback" role="status" ref={notice} tabIndex={-1}>
                {t("答案已提交，准备下一题")}
              </div>
            )}
            {phase === "feedback" && current && feedback(current, false, notice)}
          </div>
          <div className="line pair-actions">
            {answered && (
              <Button
                className="advance"
                key="advance"
                onClick={(event) => {
                  session.next();
                  void play(session, event.detail === 0);
                }}
              >
                <Play />
                {t("播放下一题")}
              </Button>
            )}
            <Button key="stop" className="end-pair" variant="ghost" onClick={cancel}>
              <Square />
              {phase === "playing" ? t("取消播放") : t("结束训练")}
            </Button>
            {phase === "waiting" && p.replay && (
              <Button
                className="advance"
                key="replay"
                variant="outline"
                onClick={(event) => play(session, event.detail === 0)}
              >
                <RotateCcw />
                {t("重播")}
              </Button>
            )}
          </div>
        </section>
      )}
    </div>
  );
}
