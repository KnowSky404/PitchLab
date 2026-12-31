import { useLayoutEffect, useRef, useState } from "react";
import { Volume2 } from "lucide-react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { note } from "../domain/music";
import {
  choices,
  feedback,
  perNote,
  reference,
  replayLimit,
  results,
  type NoteSet,
  type Round,
} from "../domain/training/guidedNotes";
import type { Mode } from "../domain/training/protocol";
import { guided as c } from "../i18n/guidedNotes";
import { t } from "../i18n/locale";
import { useGuidedNotes } from "./useGuidedNotes";

const name = (midi: number) => note(midi).name;
const setLabel = (set: NoteSet) => choices(set).map(name).join(" / ");
const modeLabel = (mode: Mode) => (mode === "practice" ? t("练习") : t("测评"));
function Limits({ set }: { set: NoteSet }) {
  return (
    <div>
      <p>
        {c.chance} · {set === "two" ? "50%" : "33⅓%"}
      </p>
      <small>{c.limits}</small>
    </div>
  );
}
function Report({ round }: { round: Round }) {
  const result = results(round);
  if (!result) return <div role="alert">{c.fail}</div>;
  return (
    <>
      <h2>
        {c.total} · {result.correct} / {result.n}
      </h2>
      <small>{c.tuning}</small>
      <dl>
        {result.rows.map((row) => (
          <div key={row.target} className="border-b border-[var(--rule)] py-3">
            <dt>
              <strong>
                {c.target} {name(row.target)}
              </strong>
            </dt>
            <dd>
              {t("正确")} {row.correct}/{row.n} · {t("错误")} {row.errors}
            </dd>
            {row.errors > 0 && (
              <dd>
                <small>
                  {c.mistakes} ·{" "}
                  {row.mistakes
                    .filter((m) => m.count)
                    .map((m) => `${name(m.choice)} × ${m.count}`)
                    .join(" · ")}
                </small>
              </dd>
            )}
          </div>
        ))}
      </dl>
      <details>
        <summary className="min-h-11">{c.review}</summary>
        <ol>
          {result.trials.map(({ number, target, answer }) => {
            return (
              <li key={number} className="py-2">
                {number} · {target === answer ? t("回答正确") : t("回答错误")} · {c.target}{" "}
                {name(target)} · {c.choice} {name(answer)}
              </li>
            );
          })}
        </ol>
      </details>
      <Limits set={round.set} />
    </>
  );
}

export default function GuidedNotes() {
  const {
    settings: { volume },
  } = useData();
  const [set, select] = useState<NoteSet>("two");
  const [mode, switchMode] = useState<Mode>("practice");
  const { screen, play, choose, stop } = useGuidedNotes(volume);
  const previewButton = useRef<HTMLButtonElement | null>(null);
  const status = useRef<HTMLDivElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const phase = screen.kind === "block" ? screen.round.phase : screen.kind;
  const section = screen.kind === "block" ? (phase === "done" ? "done" : "active") : "setup";
  useLayoutEffect(() => {
    if (section === "setup" && (!document.hasFocus() || document.activeElement?.closest("header")))
      return;
    if (section) heading.current?.focus();
  }, [section]);
  useLayoutEffect(() => {
    if (phase === "setup" && previewButton.current) {
      if (document.activeElement === document.body) previewButton.current.focus();
      previewButton.current = null;
    }
    if ((phase === "ready" || phase === "next") && document.activeElement === document.body)
      status.current?.focus();
  }, [phase]);
  if (screen.kind === "block") {
    const r = screen.round;
    const next = phase === "next";
    const done = phase === "done";
    const last = r.mode === "practice" ? feedback(r) : null;
    return (
      <div className="stack narrow [&_button]:scroll-mb-24">
        <h1 ref={heading} tabIndex={-1}>
          {done ? c.report : c.question}
        </h1>
        <section className="panel stack">
          <strong>
            {t("参考音辨音")} v{r.version} · {modeLabel(r.mode)} · {c.reference} · {setLabel(r.set)}{" "}
            · {t("主音量")} {r.volume}%
          </strong>
          <div role="status" tabIndex={-1} ref={status}>
            {!done && (
              <h2>
                {r.answers.length + Number(!next)} / {r.pairs.length}
              </h2>
            )}
            {last ? (
              <>
                <strong>{last.target === last.choice ? t("回答正确") : t("回答错误")}</strong>
                <p>
                  {c.target} {name(last.target)} · {c.choice} {name(last.choice)}
                </p>
              </>
            ) : (
              !done && (
                <p>
                  {next
                    ? t("答案已提交，准备下一题")
                    : phase === "ready"
                      ? t("播放完毕，请选择答案")
                      : t("正在播放，请仔细听…")}
                </p>
              )
            )}
          </div>
          {done ? (
            <>
              <Report round={r} />
              <Button onClick={stop}>{c.reset}</Button>
            </>
          ) : next ? (
            <Button onClick={() => play(r.set, "more")}>{t("播放下一题")}</Button>
          ) : (
            <>
              <div className="flex flex-wrap gap-3">
                {choices(r.set).map((midi) => (
                  <Button
                    key={midi}
                    className="min-h-16 flex-1 text-xl"
                    disabled={phase !== "ready"}
                    onClick={() => choose(midi)}
                  >
                    {name(midi)}
                  </Button>
                ))}
              </div>
              {r.mode === "practice" && (
                <Button
                  variant="outline"
                  disabled={phase !== "ready" || r.replays >= replayLimit}
                  onClick={() => play(r.set, "more")}
                >
                  {t("重播")} · {r.replays}/{replayLimit}
                </Button>
              )}
            </>
          )}
          {!done && (
            <>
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
  const busy = screen.kind === "preview";
  return (
    <div className="narrow stack [&_button]:scroll-mb-24">
      <div>
        <h1 ref={heading} tabIndex={-1}>
          {t("参考音辨音")}
        </h1>
        <p>{c.intro}</p>
        <small>{c.tuning}</small>
      </div>
      {!busy && (screen.error || screen.unanswered !== undefined) && (
        <div role="alert">
          {screen.error && <p>{c.fail}</p>}
          {screen.unanswered !== undefined && (
            <p>
              {c.interrupted} · {screen.unanswered}
            </p>
          )}
        </div>
      )}
      <section className="panel stack">
        <fieldset disabled={busy}>
          <legend className="mb-2 font-semibold">{c.set}</legend>
          <div className="toggle [&_button]:px-1!">
            {(["two", "three"] as const).map((key) => (
              <button
                type="button"
                key={key}
                aria-pressed={set === key}
                onClick={() => select(key)}
              >
                {setLabel(key)}
              </button>
            ))}
          </div>
        </fieldset>
        <div>
          <h2>{c.preview}</h2>
          <small>{c.safety}</small>
          <div className="mt-3 flex flex-wrap gap-3">
            {([reference, ...choices(set)] as const).map((midi) => (
              <Button
                key={midi}
                variant="outline"
                disabled={busy}
                onClick={(e) => {
                  previewButton.current = e.currentTarget;
                  play(set, midi);
                }}
              >
                <Volume2 aria-hidden="true" />
                {name(midi)}
              </Button>
            ))}
          </div>
          {busy && (
            <div role="status" className="line flex-wrap">
              <strong>
                {t("正在播放，请仔细听…")} {name(screen.pitch)}
              </strong>
              <Button variant="ghost" onClick={stop}>
                {t("取消播放")}
              </Button>
            </div>
          )}
        </div>
        <fieldset disabled={busy}>
          <legend className="mb-2 font-semibold">{c.mode}</legend>
          <div className="toggle [&_button]:px-1!">
            {(["practice", "assessment"] as const).map((key) => (
              <button
                type="button"
                key={key}
                aria-pressed={mode === key}
                onClick={() => switchMode(key)}
              >
                {modeLabel(key)}
              </button>
            ))}
          </div>
          <p>{c[mode]}</p>
        </fieldset>
        <div>
          <strong>
            {c.pairs} · {choices(set).length * perNote[mode]}
          </strong>
          <Limits set={set} />
          <small>{c.scope}</small>
        </div>
        <Button disabled={busy} onClick={() => play(set, mode)}>
          {c.begin} · {t("主音量")} {volume}%
        </Button>
      </section>
    </div>
  );
}
