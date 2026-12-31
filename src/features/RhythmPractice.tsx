import { ListeningTurn, PracticeAgain } from "./ListeningTurn";
import { useLayoutEffect, useRef, type ReactNode } from "react";
import { Button } from "../components/Button";
import { useData } from "../app/data";
import { bpm } from "../domain/training/pulse";
import { replayLimit } from "../domain/training/twoChoicePractice";
import { rhythm } from "../i18n/beat";
import { t } from "../i18n/locale";
import { useListeningPractice, type Block, type Rules } from "./useListeningPractice";

type RhythmBlock = Block & { readonly version: 1; readonly replays: number };
type Props<B extends RhythmBlock, C extends string> = {
  rules: Rules<B, C>;
  title: string;
  choices: readonly [C, C];
  copy: Record<C | "intro" | "question" | "rule" | "block" | "caveat", string>;
  feedback: (block: B) => { correct: boolean; choice: C; explanation: ReactNode } | null;
};

export function RhythmPractice<B extends RhythmBlock, C extends string>({
  rules,
  title,
  choices,
  copy: c,
  feedback,
}: Props<B, C>) {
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
        <h1>{title}</h1>
        <section className="panel stack">
          <div role="status" ref={status} tabIndex={-1}>
            {screen.error && <strong>{rhythm.error}</strong>}
            {screen.unanswered !== undefined && (
              <p>
                {rhythm.missing} · {screen.unanswered}
              </p>
            )}
            <p>{c.intro}</p>
          </div>
          <div>
            <strong>{c.rule}</strong>
            <p>{c.block}</p>
          </div>
          <div>
            <small>{c.caveat}</small>
            <small>{rhythm.limits}</small>
            <small>{rhythm.safety}</small>
          </div>
          <Button onClick={play}>
            {rhythm.begin} · {t("主音量")} {volume}%
          </Button>
        </section>
      </div>
    );
  const { block } = screen;
  const ready = phase === "ready";
  const done = phase === "done";
  const result = feedback(block);
  const conditions = (
    <>
      {t("练习")} v{block.version} · {block.index + 1} / {block.prompts.length} · {bpm} BPM ·{" "}
      {t("主音量")} {block.volume}%
    </>
  );
  const explanation = result && (
    <>
      <h2>
        {result.correct ? t("回答正确") : t("回答错误")} · {c[result.choice]}
      </h2>
      {result.explanation}
    </>
  );
  return (
    <div className="narrow stack" data-stage={done ? "result" : "focus"}>
      <h1>{done ? rhythm.finished : c.question}</h1>
      <section className="panel stack">
        {done ? (
          <>
            <div role="status" ref={status} tabIndex={-1}>
              <small>{conditions}</small>
              {explanation}
            </div>
            <p>{c.caveat}</p>
            <PracticeAgain play={play} />
            <Button variant="outline" onClick={stop}>
              {rhythm.back}
            </Button>
          </>
        ) : (
          <ListeningTurn
            conditions={conditions}
            ready={ready}
            options={choices}
            label={(choice) => c[choice]}
            choose={choose}
            feedback={explanation}
            replay={{ count: block.replays, limit: replayLimit }}
            play={play}
            stop={stop}
            stopLabel={rhythm.stop}
            safety={rhythm.safety}
          />
        )}
      </section>
    </div>
  );
}
