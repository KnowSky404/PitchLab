import { LocalSave } from "./LocalResults";
import { LocalLink } from "./LocalLink";
import { useLayoutEffect, useRef, useState } from "react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import {
  differences,
  key,
  results,
  type Difference,
  type Round,
} from "../domain/training/comparison";
import type { Mode } from "../domain/training/protocol";
import { compare as c } from "../i18n/comparison";
import { t } from "../i18n/locale";
import { useComparison } from "./useComparison";

function feedback(round: Round, i: number) {
  const truth = key(round.task, round.pairs[i]);
  const choices = round.task === "gain" ? c.gainChoices : c.pitchChoices;
  const [a, b] = round.pairs[i];
  return (
    <div>
      <strong>
        {i + 1} · {round.answers[i].choice === truth ? t("回答正确") : t("回答错误")}
      </strong>
      <p>
        {c.answer} · {choices[truth]}
      </p>
      <small>
        {a.frequencyHz.toFixed(2)} Hz → {b.frequencyHz.toFixed(2)} Hz · {a.peakGain} → {b.peakGain}{" "}
        · {t("重播")} × {round.answers[i].replays}
      </small>
    </div>
  );
}

function Report({ round }: { round: Round }) {
  const data = results(round);
  if (!data) return null;
  const choices = round.task === "gain" ? c.gainChoices : c.pitchChoices;
  const pct = (x: number) => `${(x * 100).toFixed(1)}%`;
  function row(
    label: string,
    { n, correct, interval }: NonNullable<ReturnType<typeof results>>["total"],
  ) {
    return (
      <div key={label} className="line flex-wrap border-b border-[var(--rule)] py-2">
        <dt>{label}</dt>
        <dd className="tabular-nums">
          <strong>
            {correct}/{n} · {pct(correct / n)}
          </strong>{" "}
          · {pct(interval.low)}–{pct(interval.high)}
        </dd>
      </div>
    );
  }
  const pitch = data.pitch;
  return (
    <>
      <p>{c.wilson}</p>
      <dl>
        {row(c.total, data.total)}
        {data.byAnswer.map((s, i) => row(choices[i], s))}
        {pitch && (
          <>
            {row(c.unequal, pitch.unequal)}
            {row(c.aligned, pitch.aligned[0])}
            {row(c.opposed, pitch.aligned[1])}
            {pitch.cells.flatMap((cell) => [
              row(c[cell.order], cell.all),
              ...cell.byAnswer.map((s, i) => row(`${c[cell.order]} · ${choices[i]}`, s)),
            ])}
          </>
        )}
      </dl>
      <details>
        <summary className="min-h-11">{c.review}</summary>
        <ol className="stack">
          {round.answers.map((response, i) => (
            <li key={response.number}>{feedback(round, i)}</li>
          ))}
        </ol>
      </details>
    </>
  );
}

export function Comparison() {
  const {
    settings: { volume },
  } = useData();
  const [gain, setGain] = useState(false);
  const [difference, setDifference] = useState<Difference>(100);
  const [mode, setMode] = useState<Mode>("practice");
  const { state, begin, listen, more, choose, stop, reset } = useComparison(volume);
  const heading = useRef<HTMLHeadingElement>(null);
  const section =
    state.kind === "block" ? (state.round.phase === "done" ? "done" : "active") : "setup";
  const previous = useRef(section);
  useLayoutEffect(() => {
    // On a slow first visit the user may already be adjusting the header volume.
    if (
      previous.current !== section ||
      (document.hasFocus() && document.activeElement === document.body)
    )
      heading.current?.focus();
    previous.current = section;
  }, [section]);
  const status = useRef<HTMLDivElement>(null);
  const phase = state.kind === "block" ? state.round.phase : null;
  useLayoutEffect(() => {
    if ((phase === "answer" || phase === "next") && document.activeElement === document.body)
      status.current?.focus();
  }, [phase]);
  const hint = gain ? c.gainHint : c.pitchHint;
  if (state.kind === "block") {
    const r = state.round;
    const i = r.answers.length;
    const choices = gain ? c.gainChoices : c.pitchChoices;
    const ready = r.phase === "answer";
    const playing = r.phase === "playing";
    const next = r.phase === "next";
    return (
      <div className="stack narrow">
        <h1 ref={heading} tabIndex={-1}>
          {section === "done" ? c.result : gain ? c.question : t("第二个音更高还是更低？")}
        </h1>
        <section className="panel stack">
          <strong>
            {gain ? c.gain : c.pitch} v1 · {mode === "practice" ? t("练习") : t("测评")} ·{" "}
            {gain ? "A4" : `${difference} ${t("音分")}`} · {t("主音量")} {r.volume}%
          </strong>
          {section === "done" ? (
            <>
              {r.mode === "practice" && <div role="status">{feedback(r, i - 1)}</div>}
              <Report round={r} />
              <p>{hint}</p>
              <p>{c.limits}</p>
              <LocalSave key={volume} snapshot={state.snapshot} reset={reset} />
            </>
          ) : (
            <>
              <div role="status" tabIndex={-1} ref={status}>
                <h2>
                  {next ? i : i + 1} / {r.pairs.length} {playing && c.listening}
                </h2>
                {next && mode === "practice" && feedback(r, i - 1)}
              </div>
              <div className="flex flex-wrap gap-3">
                {next ? (
                  <Button onClick={more}>{t("播放下一题")}</Button>
                ) : (
                  <>
                    <Button disabled={!ready} onClick={() => choose(0)}>
                      {choices[0]}
                    </Button>
                    <Button disabled={!ready} onClick={() => choose(1)}>
                      {choices[1]}
                    </Button>
                    {mode === "practice" && (
                      <Button variant="outline" disabled={!ready || r.replays >= 32} onClick={more}>
                        {t("重播")} · {r.replays}/32
                      </Button>
                    )}
                  </>
                )}
              </div>
              <Button variant="ghost" onClick={stop}>
                {c.stop}
              </Button>
              <small>{c.warning}</small>
            </>
          )}
        </section>
      </div>
    );
  }
  const busy = state.kind === "demo";
  return (
    <div className="stack narrow">
      <h1 ref={heading} tabIndex={-1}>
        {c.title}
      </h1>
      <p>{c.notice}</p>
      <LocalLink />
      {state.kind === "setup" && (state.error || state.missing !== undefined) && (
        <div role="alert">
          {state.error && <p>{c.failed}</p>}
          {state.missing !== undefined && (
            <p>
              {c.missing} · {state.missing}
            </p>
          )}
        </div>
      )}
      <section className="panel stack">
        <div className="flex flex-wrap gap-4">
          <label className="grid min-w-0 gap-2 [&_select]:min-w-0">
            {c.task}
            <select
              disabled={busy}
              value={gain ? "gain" : "pitch"}
              onChange={(e) => setGain(e.target.value === "gain")}
            >
              <option value="pitch">{c.pitch}</option>
              <option value="gain">{c.gain}</option>
            </select>
          </label>
          {!gain && (
            <label className="grid min-w-0 gap-2 [&_select]:min-w-0">
              {c.delta}
              <select
                disabled={busy}
                value={difference}
                onChange={(e) => setDifference(Number(e.target.value) as Difference)}
              >
                {differences.map((d) => (
                  <option value={d} key={d}>
                    {d} {t("音分")}
                  </option>
                ))}
              </select>
            </label>
          )}
          <label className="grid min-w-0 gap-2 [&_select]:min-w-0">
            {c.mode}
            <select disabled={busy} value={mode} onChange={(e) => setMode(e.target.value as Mode)}>
              <option value="practice">{t("练习")}</option>
              <option value="assessment">{t("测评")}</option>
            </select>
          </label>
        </div>
        <div>
          <h2>{gain ? c.question : t("第二个音更高还是更低？")}</h2>
          <p>{hint}</p>
          <p>{c.limits}</p>
        </div>
        <div>
          <strong>{c[mode]}</strong>
          <small>{c.warning}</small>
          <small>{c.ephemeral}</small>
        </div>
        <Button disabled={busy} onClick={() => begin(gain ? "gain" : difference, mode)}>
          {c.begin} · {t("主音量")} {volume}%
        </Button>
      </section>
      <section className="panel stack">
        <h2>{c.examples}</h2>
        <div className="flex flex-wrap gap-3">
          {(["gain", 700, 1200] as const).map((d) => (
            <Button key={d} variant="outline" disabled={busy} onClick={() => listen(d)}>
              {d === "gain" ? c.exampleGain : `${c.up} ${d} ${t("音分")}`}
            </Button>
          ))}
        </div>
        {busy && (
          <Button onClick={stop}>
            {c.listening} · {t("停止")}
          </Button>
        )}
      </section>
    </div>
  );
}
