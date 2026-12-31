import { ListeningTurn, PracticeAgain } from "./ListeningTurn";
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
    if (
      (phase === "setup" || phase === "done") &&
      document.hasFocus() &&
      !document.activeElement?.closest("header")
    )
      status.current?.focus();
  }, [phase]);
  if (screen.kind === "setup")
    return (
      <div data-stage="setup" className="narrow stack">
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
  const conditions = (
    <>
      {t("练习")} v{block.version} · {block.index + 1} / {block.prompts.length} · {t("主音量")}{" "}
      {block.volume}%
    </>
  );
  const explanation = result && (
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
  );
  return (
    <div className="narrow stack" data-stage={done ? "result" : "focus"}>
      <h1>{done ? c.finished : c.question}</h1>
      <section className="panel stack">
        {done ? (
          <>
            <div role="status" ref={status} tabIndex={-1}>
              <small>{conditions}</small>
              {explanation}
            </div>
            <p>{c.cue}</p>
            <PracticeAgain play={play} />
            <Button variant="outline" onClick={stop}>
              {c.back}
            </Button>
          </>
        ) : (
          <ListeningTurn
            conditions={conditions}
            ready={ready}
            options={["first", "second"] as const}
            label={(choice) => c[choice]}
            choose={choose}
            feedback={explanation}
            replay={{ count: block.replays, limit: rules.replayLimit }}
            play={play}
            stop={stop}
            stopLabel={c.stop}
            safety={c.safety}
          />
        )}
      </section>
    </div>
  );
}
