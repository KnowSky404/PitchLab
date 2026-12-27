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
    // A late setup must leave focus on a control the learner has already reached.
    if (phase === "setup" && !document.hasFocus()) return;
    if (phase === "done" || phase === "playing" || document.activeElement === document.body)
      status.current?.focus();
  }, [phase]);

  if (screen.kind === "setup")
    return (
      <div className="narrow stack">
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
  return (
    <div className="narrow stack [&_button]:scroll-mb-24">
      <h1>{done ? rhythm.finished : c.question}</h1>
      <section className="panel stack">
        <div ref={status} role="status" tabIndex={-1}>
          <small>
            {t("练习")} v{block.version} · {block.index + 1} / {block.prompts.length} · {bpm} BPM ·{" "}
            {t("主音量")} {block.volume}%
          </small>
          {result ? (
            <>
              <h2>
                {result.correct ? t("回答正确") : t("回答错误")} · {c[result.choice]}
              </h2>
              {result.explanation}
            </>
          ) : (
            <p>{ready ? t("播放完毕，请选择答案") : t("正在播放，请仔细听…")}</p>
          )}
        </div>
        {done ? (
          <>
            <p>{c.caveat}</p>
            <Button onClick={stop}>{rhythm.back}</Button>
          </>
        ) : (
          <>
            {result ? (
              <Button onClick={play}>{t("播放下一题")}</Button>
            ) : (
              <>
                <div className="flex flex-wrap gap-3">
                  {choices.map((choice) => (
                    <Button
                      key={choice}
                      className="min-h-16 flex-1"
                      disabled={!ready}
                      onKeyDown={(event) => {
                        if (event.repeat && (event.key === "Enter" || event.key === " "))
                          event.preventDefault();
                      }}
                      onClick={() => choose(choice)}
                    >
                      {c[choice]}
                    </Button>
                  ))}
                </div>
                <Button
                  variant="outline"
                  disabled={!ready || block.replays >= replayLimit}
                  onClick={play}
                >
                  {t("重播")} · {block.replays}/{replayLimit}
                </Button>
              </>
            )}
            <Button variant="ghost" onClick={stop}>
              {rhythm.stop}
            </Button>
            <small>{rhythm.safety}</small>
          </>
        )}
      </section>
    </div>
  );
}
