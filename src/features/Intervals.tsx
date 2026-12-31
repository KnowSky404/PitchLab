import { useLayoutEffect, useRef, useState } from "react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { intervals, replayLimit, steps, type SetSize } from "../domain/training/intervals";
import { intervalText as c } from "../i18n/intervals";
import { t } from "../i18n/locale";
import { distance as common } from "../i18n/relativeDistance";
import { useListeningPractice } from "./useListeningPractice";

function Diagram({ semitones }: { semitones: number }) {
  return (
    <div>
      <svg aria-hidden="true" viewBox="0 0 304 32" className="w-full my-2">
        <path d="M12 16H292" stroke="currentColor" opacity=".3" />
        <path d={`M12 16h${40 * semitones}`} stroke="var(--purple)" strokeWidth="3" />
        {[0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
          <circle
            key={i}
            cx={12 + i * 40}
            cy={16}
            r={i === 0 || i === semitones ? 8 : 4}
            stroke="currentColor"
            fill={i === 0 || i === semitones ? "currentColor" : "var(--paper)"}
          />
        ))}
      </svg>
      <small>{c.chart}</small>
    </div>
  );
}

export default function Intervals() {
  const {
    settings: { volume },
  } = useData();
  const [size, select] = useState<SetSize>("two");
  const rules = intervals[size];
  const { screen, play, choose, stop } = useListeningPractice(rules, volume);
  const status = useRef<HTMLDivElement>(null);
  const phase = screen.kind === "setup" ? "setup" : screen.block.phase;
  useLayoutEffect(() => {
    if (phase === "setup" && (!document.hasFocus() || document.activeElement?.closest("header")))
      return;
    if (
      phase === "setup" ||
      phase === "playing" ||
      phase === "done" ||
      document.activeElement === document.body
    )
      status.current?.focus();
  }, [phase]);
  if (screen.kind === "setup")
    return (
      <div className="narrow stack [&_button]:scroll-mb-24">
        <h1>{t("音程辨认练习")}</h1>
        <section className="panel stack">
          <div role="status" tabIndex={-1} ref={status}>
            {screen.error && <strong>{common.error}</strong>}
            {screen.unanswered !== undefined && (
              <p>
                {common.missing} · {screen.unanswered}
              </p>
            )}
            <p>{c.intro}</p>
            <small>{c.tuning}</small>
          </div>
          <fieldset>
            <legend className="mb-2 font-semibold">{c.set}</legend>
            <div className="toggle [&_button]:px-1!">
              {(["two", "three"] as const).map((key) => (
                <button
                  key={key}
                  type="button"
                  aria-pressed={key === size}
                  onClick={() => {
                    if (key !== size) {
                      stop();
                      select(key);
                    }
                  }}
                >
                  {c[key]}
                </button>
              ))}
            </div>
            <ul className="mt-3">
              {rules.choices.map((key) => (
                <li key={key} className="flex flex-wrap justify-between gap-x-3 py-1">
                  <strong>{c[key]}</strong>
                  <span>
                    {steps[key]} {c.steps} · {steps[key] * 100} {t("音分")}
                  </span>
                </li>
              ))}
            </ul>
          </fieldset>
          <div>
            <p>
              {size === "two" ? c.eight : c.twelve} {c.replay}
            </p>
            <small>{c.cue}</small>
            <small>{common.limits}</small>
            <small>{common.safety}</small>
          </div>
          <Button onClick={play}>
            {common.begin} · {t("主音量")} {volume}%
          </Button>
        </section>
      </div>
    );
  const { block } = screen;
  const result = rules.feedback(block);
  const ready = phase === "ready";
  const done = phase === "done";
  return (
    <div className="narrow stack [&_button]:scroll-mb-24">
      <h1>{done ? common.finished : c.question}</h1>
      <section className="panel stack">
        <div role="status" ref={status} tabIndex={-1}>
          <small>
            {t("练习")} v{block.version} · {c[size]} · {block.index + 1} / {block.prompts.length} ·{" "}
            {t("主音量")} {block.volume}%
          </small>
          {result ? (
            <>
              <h2>
                {result.correct ? t("回答正确") : t("回答错误")} · {c[result.target]}
              </h2>
              <p>
                {result.semitones} {c.steps} · {result.semitones * 100} {t("音分")}
              </p>
              {!result.correct && (
                <p>
                  {c.picked} · {c[result.choice]}
                </p>
              )}
              <Diagram semitones={result.semitones} />
            </>
          ) : (
            <p>{ready ? t("播放完毕，请选择答案") : t("正在播放，请仔细听…")}</p>
          )}
        </div>
        {done ? (
          <>
            <p>{c.cue}</p>
            <Button onClick={stop}>{common.back}</Button>
          </>
        ) : (
          <>
            {result ? (
              <Button onClick={play}>{t("播放下一题")}</Button>
            ) : (
              <>
                <div className="grid gap-3">
                  {block.choices.map((key) => (
                    <Button
                      key={key}
                      disabled={!ready}
                      onKeyDown={(e) => {
                        if (e.repeat && (e.key === "Enter" || e.key === " ")) e.preventDefault();
                      }}
                      onClick={() => choose(key)}
                    >
                      {c[key]} · {steps[key]} {c.steps}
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
              {common.stop}
            </Button>
            <small>{common.safety}</small>
          </>
        )}
      </section>
    </div>
  );
}
