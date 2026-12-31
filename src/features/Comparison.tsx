import { ListeningTurn } from "./ListeningTurn";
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
  useLayoutEffect(() => {
    if (section !== "active" && document.hasFocus() && !document.activeElement?.closest("header"))
      heading.current?.focus();
  }, [section]);
  const hint = gain ? c.gainHint : c.pitchHint;
  if (state.kind === "block") {
    const r = state.round;
    const i = r.answers.length;
    const choices = gain ? c.gainChoices : c.pitchChoices;
    const ready = r.phase === "answer";
    const next = r.phase === "next";
    return (
      <div className="stack narrow" data-stage={section === "done" ? "result" : "focus"}>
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
              <LocalSave
                key={volume}
                snapshot={state.snapshot}
                reset={reset}
                repeat={() => begin(r.task, r.mode)}
                nextVolume={volume}
              />
            </>
          ) : (
            <ListeningTurn
              conditions={
                <>
                  {next ? i : i + 1} / {r.pairs.length}
                </>
              }
              ready={ready}
              options={[0, 1] as const}
              label={(choice) => choices[choice]}
              choose={choose}
              feedback={
                next && (mode === "practice" ? feedback(r, i - 1) : t("答案已提交，准备下一题"))
              }
              replay={mode === "practice" ? { count: r.replays, limit: 32 } : undefined}
              play={more}
              stop={stop}
              stopLabel={c.stop}
              safety={c.warning}
            />
          )}
        </section>
      </div>
    );
  }
  const busy = state.kind === "demo";
  return (
    <div className="stack narrow" data-stage="setup">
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
