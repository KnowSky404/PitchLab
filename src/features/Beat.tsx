import { useLayoutEffect, useRef } from "react";
import { Button } from "../components/Button";
import { useData } from "../app/data";
import * as rules from "../domain/training/beat";
import { beat as c } from "../i18n/beat";
import { t } from "../i18n/locale";
import { useListeningPractice } from "./useListeningPractice";

function Explanation({ timing }: { timing: rules.Timing }) {
  return (
    <div>
      <p>{timing === "early" ? c.before : c.after}</p>
      <svg aria-hidden="true" className="my-2 w-full" viewBox="0 0 320 36">
        <path d="M12 18H308" stroke="currentColor" opacity=".3" />
        <path d="M284 1V35" stroke="currentColor" strokeDasharray="4 3" strokeWidth="2" />
        {[12, 80, 148, 216].map((x) => (
          <circle key={x} cx={x} cy="18" r="5" fill="currentColor" />
        ))}
        <circle cx={timing === "early" ? 267 : 301} cy="18" r="7" className="fill-violet-500" />
      </svg>
      <small>{c.diagram}</small>
    </div>
  );
}

export default function Beat() {
  const {
    settings: { volume },
  } = useData();
  const { screen, play, choose, stop } = useListeningPractice(rules, volume);
  const status = useRef<HTMLDivElement>(null);
  const phase = screen.kind === "setup" ? "setup" : screen.block.phase;
  useLayoutEffect(() => {
    if (
      phase === "setup" ||
      phase === "done" ||
      phase === "playing" ||
      document.activeElement === document.body
    )
      status.current?.focus();
  }, [phase]);

  if (screen.kind === "setup")
    return (
      <div className="narrow stack">
        <h1>{t("节拍练习")}</h1>
        <section className="panel stack">
          <div role="status" ref={status} tabIndex={-1}>
            {screen.error && <strong>{c.error}</strong>}
            {screen.unanswered !== undefined && (
              <p>
                {c.missing} · {screen.unanswered}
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
            <small>{c.limits}</small>
            <small>{c.safety}</small>
          </div>
          <Button onClick={play}>
            {c.begin} · {t("主音量")} {volume}%
          </Button>
        </section>
      </div>
    );
  const { block } = screen;
  const ready = phase === "ready";
  const done = phase === "done";
  const result = rules.feedback(block);
  return (
    <div className="narrow stack [&_button]:scroll-mb-24">
      <h1>{done ? c.finished : c.question}</h1>
      <section className="panel stack">
        <div ref={status} role="status" tabIndex={-1}>
          <small>
            {t("练习")} v{block.version} · {block.index + 1} / {block.prompts.length} · {rules.bpm}{" "}
            BPM · {t("主音量")} {block.volume}%
          </small>
          {result ? (
            <>
              <h2>
                {result.correct ? t("回答正确") : t("回答错误")} · {c[result.timing]}
              </h2>
              <Explanation timing={result.timing} />
            </>
          ) : (
            <p>{ready ? t("播放完毕，请选择答案") : t("正在播放，请仔细听…")}</p>
          )}
        </div>
        {done ? (
          <>
            <p>{c.caveat}</p>
            <Button onClick={stop}>{c.back}</Button>
          </>
        ) : (
          <>
            {result ? (
              <Button onClick={play}>{t("播放下一题")}</Button>
            ) : (
              <>
                <div className="flex flex-wrap gap-3">
                  {(["early", "late"] as const).map((choice) => (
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
