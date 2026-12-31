import { useCallback, useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { useData } from "../app/data";
import { audio } from "../audio/engine";
import { Button } from "../components/Button";
import {
  advance,
  initial,
  practiceLimit,
  stimulus,
  suggestion,
  truth,
  type Practice,
} from "../domain/training/adaptive";
import { differences } from "../domain/training/comparison";
import type { Answer } from "../domain/training/protocol";
import { adaptive as c } from "../i18n/adaptive";
import { t } from "../i18n/locale";

type Screen =
  | { phase: "intro"; notice?: string }
  | { phase: "playing" | "ready"; run: Practice; volume: number; pair: ReturnType<typeof stimulus> }
  | {
      phase: "feedback";
      run: Practice;
      volume: number;
      answer: Answer;
      hit: boolean;
      gap: number;
      blocked: boolean;
    };

function random() {
  return crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32;
}

function usePractice(volume: number) {
  const [screen, set] = useState<Screen>({ phase: "intro" });
  const live = useRef(screen);
  const watch = useRef<ReturnType<typeof audio.observePlayback> | null>(null);
  const release = useCallback(() => {
    watch.current?.dispose();
    watch.current = null;
    audio.stop();
  }, []);
  const show = useCallback((next: Screen) => {
    live.current = next;
    set(next);
  }, []);
  const exit = useCallback(
    (notice?: string) => {
      show({ phase: "intro", notice });
      release();
    },
    [release, show],
  );

  const interrupt = useCallback(() => {
    const current = live.current;
    if (current.phase !== "intro") exit(current.run.stop ? undefined : c.stopped);
  }, [exit]);
  useLayoutEffect(() => {
    function hide() {
      if (document.hidden) flushSync(interrupt);
    }
    function leave() {
      flushSync(() => exit());
    }
    document.addEventListener("visibilitychange", hide);
    window.addEventListener("pagehide", leave);
    return () => {
      document.removeEventListener("visibilitychange", hide);
      window.removeEventListener("pagehide", leave);
      if (live.current.phase !== "intro") live.current = { phase: "intro" };
      release();
    };
  }, [release, exit, interrupt]);
  useLayoutEffect(() => {
    const current = live.current;
    if (current.phase !== "intro" && current.volume !== volume) interrupt();
  }, [volume, interrupt]);

  async function play() {
    if (document.hidden || screen !== live.current) return;
    if (screen.phase !== "intro" && (screen.phase !== "feedback" || screen.run.stop)) return;
    if (screen.phase === "feedback" && !watch.current?.running()) return exit(c.error);
    const run = screen.phase === "intro" ? initial : screen.run;
    let pending: Screen;
    try {
      pending = { phase: "playing", volume, run, pair: stimulus(differences[run.index], random) };
    } catch {
      return exit(c.error);
    }
    show(pending);
    try {
      const result = await audio.playSchedule(pending.pair, volume);
      if (live.current !== pending) return;
      if (result !== "ended" || document.hidden) return exit(c.error);
      if (!watch.current) {
        const observer = audio.observePlayback(() => {
          if (watch.current === observer) exit(c.error);
        });
        watch.current = observer;
      }
      if (!watch.current.running()) return exit(c.error);
      show({ ...pending, phase: "ready" });
    } catch {
      if (live.current === pending) exit(c.error);
    }
  }

  function respond(choice: Answer) {
    if (screen !== live.current || screen.phase !== "ready") return;
    if (document.hidden || !watch.current?.running()) return exit(c.error);
    const answer = truth(screen.pair);
    const hit = choice === answer;
    const run = advance(screen.run, hit);
    show({
      phase: "feedback",
      run,
      volume,
      answer,
      hit,
      gap: differences[screen.run.index],
      blocked: run.blocks > screen.run.blocks,
    });
    if (run.stop) release();
  }
  return { screen, play, respond, exit };
}

export default function Adaptive() {
  const {
    settings: { volume },
  } = useData();
  const { screen, play, respond, exit } = usePractice(volume);
  const status = useRef<HTMLDivElement>(null);
  const phase = screen.phase;
  useLayoutEffect(() => {
    if (phase === "intro" && (!document.hasFocus() || document.activeElement?.closest("header")))
      return;
    if (phase !== "playing" && (phase === "intro" || document.activeElement === document.body))
      status.current?.focus();
  }, [phase]);
  const intro = screen.phase === "intro";
  const feedback = screen.phase === "feedback";
  const done = feedback && screen.run.stop !== null;
  const next = feedback ? suggestion(screen.run) : null;
  return (
    <div className="narrow stack">
      <h1>{t("自适应音高练习")}</h1>
      <section className="panel stack">
        <div tabIndex={-1} ref={status} role="status">
          {intro ? (
            <>
              {screen.notice && <strong>{screen.notice}</strong>}
              <h2>{t("第二个音更高还是更低？")}</h2>
              <p>{c.intro}</p>
              <p>{c.rule}</p>
              <p>
                {c.levels} · {differences.join(" · ")}
              </p>
              <p>{c.limits}</p>
            </>
          ) : (
            <>
              <small>
                {c.progress} {screen.run.count + Number(!feedback)} / {practiceLimit} ·{" "}
                {t("主音量")} {volume}%
              </small>
              {feedback ? (
                <>
                  <h2>{screen.hit ? t("回答正确") : t("回答错误")}</h2>
                  <p>
                    {t("第二个音")}
                    {screen.answer === "higher" ? t("更高") : t("更低")} · {screen.gap} {t("音分")}
                  </p>
                  {screen.run.stop === "boundary" ? (
                    <strong>{c.limit}</strong>
                  ) : next !== null ? (
                    <>
                      <h3>{c.finished}</h3>
                      <p>
                        {c.suggestion} · {next} {t("音分")}
                      </p>
                    </>
                  ) : (
                    <>
                      {screen.blocked ? <p>{c.blocked}</p> : screen.run.streak && <p>{c.held}</p>}
                      <strong>
                        {c.next} · {differences[screen.run.index]} {t("音分")}
                      </strong>
                    </>
                  )}
                </>
              ) : (
                <>
                  <h2>{t("第二个音更高还是更低？")}</h2>
                  <p>
                    {phase === "playing" ? t("正在播放，请仔细听…") : t("播放完毕，请选择答案")}
                  </p>
                </>
              )}
            </>
          )}
        </div>
        {(intro || done) && (
          <>
            <p>{c.caveat}</p>
            <small>{c.sound}</small>
          </>
        )}
        {intro ? (
          <Button onClick={play}>
            {c.start} · {t("主音量")} {volume}%
          </Button>
        ) : done ? (
          <Button onClick={() => exit()}>{c.back}</Button>
        ) : (
          <>
            {feedback ? (
              <Button onClick={play}>{t("播放下一题")}</Button>
            ) : (
              <div className="flex flex-wrap gap-3">
                <Button
                  className="flex-1"
                  disabled={phase !== "ready"}
                  onClick={() => respond("higher")}
                >
                  {t("更高")}
                </Button>
                <Button
                  className="flex-1"
                  disabled={phase !== "ready"}
                  onClick={() => respond("lower")}
                >
                  {t("更低")}
                </Button>
              </div>
            )}
            <Button variant="ghost" onClick={() => exit(c.stopped)}>
              {c.stop}
            </Button>
          </>
        )}
      </section>
    </div>
  );
}
