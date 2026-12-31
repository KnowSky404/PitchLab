import { useLayoutEffect, useRef } from "react";
import { Button } from "../components/Button";
import { useData } from "../app/data";
import * as rules from "../domain/training/relativeDistance";
import { distance as c } from "../i18n/relativeDistance";
import { t } from "../i18n/locale";
import { useListeningPractice } from "./useListeningPractice";

export default function RelativeDistance() {
  const {
    settings: { volume },
  } = useData();
  const { screen, play, choose, stop } = useListeningPractice(rules, volume);
  const status = useRef<HTMLDivElement>(null);
  const phase = screen.kind === "setup" ? "setup" : screen.block.phase;
  useLayoutEffect(() => {
    if (phase === "setup" && (!document.hasFocus() || document.activeElement?.closest("header")))
      return;
    if (phase === "setup" || phase === "done" || document.activeElement === document.body)
      status.current?.focus();
  }, [phase]);
  if (screen.kind === "setup")
    return (
      <div className="narrow stack">
        <h1>{t("音高跨度练习")}</h1>
        <section className="panel stack">
          <div ref={status} tabIndex={-1} role="status">
            {screen.error && <strong>{c.error}</strong>}
            {screen.unanswered !== undefined && (
              <p>
                {c.missing} · {screen.unanswered}
              </p>
            )}
            <p>{c.intro}</p>
          </div>
          <div>
            <strong>{c.small}</strong>
            <p>{c.large}</p>
          </div>
          <div>
            <p>{c.rule}</p>
            <small>{c.cue}</small>
            <small>{c.limits}</small>
            <small>{c.safety}</small>
          </div>
          <Button onClick={play}>
            {c.begin} · {t("主音量")} {volume}%
          </Button>
        </section>
      </div>
    );
  const block = screen.block;
  const ready = phase === "ready";
  const done = phase === "done";
  const result = rules.feedback(block);
  return (
    <div className="narrow stack">
      <h1>{done ? c.finished : c.question}</h1>
      <section className="panel stack">
        <div ref={status} role="status" tabIndex={-1}>
          <small>
            {t("练习")} v{block.version} · {block.index + 1} / {block.prompts.length} ·{" "}
            {t("主音量")} {block.volume}%
          </small>
          {result ? (
            <>
              <h2>
                {result.correct ? t("回答正确") : t("回答错误")} · {c[result.larger]}
              </h2>
              <p>
                {c.first} · {result.first} {t("音分")}
              </p>
              <p>
                {c.second} · {result.second} {t("音分")}
              </p>
            </>
          ) : (
            <p>{ready ? t("播放完毕，请选择答案") : t("正在播放，请仔细听…")}</p>
          )}
        </div>
        {done ? (
          <>
            <p>{c.cue}</p>
            <Button onClick={stop}>{c.back}</Button>
          </>
        ) : (
          <>
            {result ? (
              <Button onClick={play}>{t("播放下一题")}</Button>
            ) : (
              <>
                <div className="flex flex-wrap gap-3">
                  <Button className="flex-1" disabled={!ready} onClick={() => choose("first")}>
                    {c.first}
                  </Button>
                  <Button className="flex-1" disabled={!ready} onClick={() => choose("second")}>
                    {c.second}
                  </Button>
                </div>
                <Button
                  variant="outline"
                  disabled={!ready || block.replays >= rules.replayLimit}
                  onClick={play}
                >
                  {t("重播")} · {block.replays}/{rules.replayLimit}
                </Button>
              </>
            )}
            <Button variant="ghost" onClick={stop}>
              {c.stop}
            </Button>
            <small>{c.safety}</small>
          </>
        )}
      </section>
    </div>
  );
}
