import { useCallback, useState, useRef, useLayoutEffect } from "react";
import { Link } from "react-router";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { wilson } from "../domain/training/evidence";
import { differences } from "../domain/training/comparison";
import { t, tr } from "../i18n/locale";
import { compare } from "../i18n/comparison";
import { local as l } from "../i18n/localResults";
import {
  comparisonStore,
  comparisonTask,
  type ComparisonReview,
} from "../storage/exercises/comparisons";
import type { Attempt } from "../storage/exercises/format";
import { useLocalAction } from "./useLocalAction";
import { LocalLink } from "./LocalLink";

function describe(row: Attempt) {
  const task = comparisonTask(row);
  return [
    task === "gain" ? compare.gain : `${compare.pitch} · ${task} ${t("音分")}`,
    "v1",
    row.mode === "practice" ? t("练习") : t("测评"),
    `${t("主音量")} ${row.conditions.volume}%`,
    `${row.conditions.sampleRateHz} Hz`,
    row.endedAt,
  ].join(" · ");
}

function identity(row: Attempt) {
  return `${describe(row)} · ${l.id} ${row.attemptId}`;
}

function DeletePreview({
  action,
  trigger,
}: {
  action: ReturnType<typeof useLocalAction>;
  trigger: HTMLButtonElement;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const { stage, cancelPreview } = action;
  const token = stage.type === "prompt" ? stage.token : undefined;
  useLayoutEffect(() => {
    const panel = dialog.current;
    if (!panel || !token) return;
    const place = () => {
      const anchor = trigger.getBoundingClientRect();
      const above = anchor.top - panel.offsetHeight - 8;
      const bottom = innerHeight - panel.offsetHeight - 8;
      panel.style.top = `${Math.max(8, Math.min(bottom, above >= 8 ? above : anchor.bottom + 8))}px`;
      panel.style.left = `${Math.max(8, Math.min(innerWidth - panel.offsetWidth - 8, anchor.right - panel.offsetWidth))}px`;
    };
    // Keep the panel non-modal. Safari pointer activation and clicks on
    // blank areas can blur Cancel without supplying a relatedTarget.
    const outside = (event: Event) => {
      if (event.composedPath().includes(panel) || !cancelPreview(token)) return;
      // Let the browser move focus first. A blank click leaves it on the body,
      // but a new control or a replacement preview owns its own focus.
      requestAnimationFrame(() => {
        const focused = document.activeElement;
        if (
          trigger.isConnected &&
          !document.hidden &&
          (focused === document.body || (!panel.isConnected && panel.contains(focused)))
        ) {
          trigger.focus({ preventScroll: true });
        }
      });
    };
    const onEscape = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || !cancelPreview(token)) return;
      event.preventDefault();
      trigger.focus({ preventScroll: true });
    };
    place();
    panel.querySelector("button")?.focus({ preventScroll: true });
    document.addEventListener("pointerdown", outside, true);
    document.addEventListener("focusin", outside, true);
    document.addEventListener("click", outside, true);
    document.addEventListener("keydown", onEscape, true);
    window.addEventListener("resize", place);
    window.addEventListener("scroll", place);
    return () => {
      document.removeEventListener("pointerdown", outside, true);
      document.removeEventListener("focusin", outside, true);
      document.removeEventListener("click", outside, true);
      document.removeEventListener("keydown", onEscape, true);
      window.removeEventListener("resize", place);
      window.removeEventListener("scroll", place);
    };
  }, [trigger, token, cancelPreview]);
  if (stage.type !== "prompt") return null;
  function dismiss() {
    if (token && cancelPreview(token)) trigger.focus({ preventScroll: true });
  }
  return (
    <dialog
      className="panel delete-preview"
      open
      ref={dialog}
      aria-labelledby="delete-title"
      aria-describedby="delete-scope"
    >
      <h2 id="delete-title">{stage.intent.title}</h2>
      <p id="delete-scope">{stage.intent.detail}</p>
      <div className="flex flex-wrap gap-3">
        <Button variant="outline" onClick={dismiss}>
          {l.cancel}
        </Button>
        <Button variant="danger" onClick={action.confirm}>
          {stage.intent.title}
        </Button>
      </div>
    </dialog>
  );
}

function Access({ action }: { action: ReturnType<typeof useLocalAction> }) {
  const { stage } = action;
  const prompt = useRef<HTMLParagraphElement>(null);
  useLayoutEffect(() => {
    if (stage.type === "prompt" && !stage.intent.trigger) prompt.current?.focus();
  }, [stage]);
  return (
    <>
      <small>{l.privacy}</small>
      <label className="flex items-center gap-3 min-h-11">
        <input
          type="checkbox"
          checked={action.allowed}
          onChange={(e) => action.consent(e.target.checked)}
        />
        {l.permission}
      </label>
      {stage.type === "busy" && <p role="status">{l.wait}</p>}
      {stage.type === "prompt" && stage.intent.trigger && (
        <DeletePreview trigger={stage.intent.trigger} action={action} />
      )}
      {stage.type === "prompt" && !stage.intent.trigger && (
        <div className="panel stack wrap-anywhere">
          <p role="status" tabIndex={-1} ref={prompt}>
            {stage.intent.detail}
          </p>
          <Button onClick={action.confirm}>{stage.intent.title}</Button>
          <Button variant="outline" onClick={action.cancel}>
            {l.cancel}
          </Button>
        </div>
      )}
      {action.message && <p role={action.error ? "alert" : "status"}>{action.message}</p>}
    </>
  );
}
const noop = () => {};
export function LocalSave({
  snapshot,
  reset,
  repeat,
  nextVolume,
}: {
  snapshot?: Attempt;
  reset: () => void;
  repeat: () => void;
  nextVolume: number;
}) {
  const action = useLocalAction(noop);
  function preview(row: Attempt) {
    void action.run(async (signal) => {
      const review = await comparisonStore.review(signal);
      const plan = review.previewSave(row);
      return () => {
        if (plan.present) return action.revoke(l.present);
        action.prompt({
          title: l.confirmSave,
          detail: `${identity(row)} · ${l.count} ${review.attempts.length} → ${review.attempts.length + 1}`,
          execute: plan.confirm,
          success: l.saved,
        });
      };
    });
  }
  return (
    <section className="stack wrap-anywhere">
      <h2>{l.title}</h2>
      <p>{l.unsaved}</p>
      {snapshot ? (
        <>
          <details>
            <summary className="min-h-11">{l.details}</summary>
            <p>
              {identity(snapshot)} · {snapshot.startedAt} · {l.time}{" "}
              {snapshot.durationMs.toFixed(1)} ms
            </p>
            <ol>
              {snapshot.trials.map((trial) => (
                <li key={trial.order}>
                  {trial.order} · {l.response}{" "}
                  {
                    (comparisonTask(snapshot) === "gain"
                      ? compare.gainChoices
                      : compare.pitchChoices)[trial.response]
                  }{" "}
                  · {trial.responseMs.toFixed(1)} ms · {t("重播")} × {trial.replays}
                </li>
              ))}
            </ol>
          </details>
          <Access action={action} />
          {action.stage.type === "idle" && (
            <Button disabled={!action.allowed} onClick={() => preview(snapshot)}>
              {l.preview}
            </Button>
          )}
        </>
      ) : (
        <p role="alert">{l.unavailable}</p>
      )}
      <LocalLink />
      <Button
        disabled={action.stage.type !== "idle"}
        onClick={() => {
          if (
            window.confirm(
              tr(
                "开始新一组并放弃当前屏幕上的结果？本机已存记录不受影响。",
                "Play another block and discard the on-screen result? Stored records will remain.",
              ),
            )
          )
            repeat();
        }}
      >
        {tr("再来一组", "Repeat block")} · {t("主音量")} {nextVolume}%
      </Button>
      <Button
        variant="outline"
        onClick={() => {
          if (window.confirm(l.discard)) reset();
        }}
      >
        {compare.reset}
      </Button>
    </section>
  );
}

function requestDownload(text: string) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  a.download = "pitchlab-comparisons.json";
  try {
    a.click();
  } finally {
    setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  }
}

function Summary({ entry }: { entry: ComparisonReview["attempts"][number] }) {
  const {
    row,
    summary: { correct, total },
  } = entry;
  const interval = wilson(correct, total);
  const percent = (n: number) => `${(100 * n).toFixed(1)}%`;
  return (
    <div className="wrap-anywhere">
      <p>{describe(row)}</p>
      {interval && (
        <strong>
          {correct}/{total} · {percent(correct / total)} · {percent(interval.low)}–
          {percent(interval.high)}
        </strong>
      )}
      <small>
        {l.id} {row.attemptId}
      </small>
    </div>
  );
}

function Records() {
  const [review, setReview] = useState<ComparisonReview>();
  const [selection, select] = useState<string[]>([]);
  const [task, setTask] = useState("");
  const [mode, setMode] = useState("");
  const clear = useCallback(() => {
    setReview(undefined);
    select([]);
    setTask("");
    setMode("");
  }, []);
  const action = useLocalAction(clear);
  const idle = action.stage.type === "idle";
  const deleting = action.stage.type === "prompt" && !!action.stage.intent.trigger;
  function read() {
    void action.run(async (signal) => {
      const current = await comparisonStore.review(signal);
      return () => {
        clear();
        setReview(current);
      };
    });
  }
  function restore(review: ComparisonReview, file: File) {
    void action.run(async (signal) => {
      const plan = await review.previewImport(file, signal);
      return () =>
        action.prompt({
          title: l.restore,
          detail: `${l.add} ${plan.additions} · ${l.duplicates} ${plan.duplicates} · ${l.count} ${review.attempts.length} → ${review.attempts.length + plan.additions}`,
          execute: plan.confirm,
          success: `${l.done} ${l.add} ${plan.additions}`,
        });
    });
  }
  function download(review: ComparisonReview, ids?: string[]) {
    void action.run(async (signal) => {
      await review.verify(signal);
      const content = ids ? review.exportSelected(ids) : review.exportAll();
      return () => {
        requestDownload(content);
        action.show(l.requested);
      };
    });
  }
  function scope() {
    action.cancel();
    select([]);
  }
  const rows =
    review?.attempts
      .filter(
        ({ row }) =>
          (!task || String(comparisonTask(row)) === task) && (!mode || mode === row.mode),
      )
      .sort((a, b) => b.row.endedAt.localeCompare(a.row.endedAt)) ?? [];
  return (
    <div className="stack narrow">
      <h1>{l.title}</h1>
      <Link to="/compare" className="text-link min-h-11">
        {compare.title}
      </Link>
      <section className="panel stack wrap-anywhere">
        <Access action={action} />
        {(idle || deleting) && (
          <Button disabled={!idle || !action.allowed} onClick={read}>
            {l.open}
          </Button>
        )}
        {review && (
          <>
            <p>{l.exportNotice}</p>
            <strong>
              {l.count} {review.attempts.length} · {l.selected} {selection.length}
            </strong>
            <div className="flex flex-wrap gap-3">
              <Button
                variant="outline"
                disabled={!idle || !selection.length}
                onClick={() => download(review, selection)}
              >
                {l.selectedDownload}
              </Button>
              <Button
                variant="outline"
                disabled={!idle || !review.attempts.length}
                onClick={() => download(review)}
              >
                {l.download}
              </Button>
            </div>
            <label>
              {l.import}
              <input
                className="block max-w-full min-h-11"
                type="file"
                onClick={action.cancel}
                ref={(node) => {
                  if (!node) return;
                  node.addEventListener("cancel", action.cancel);
                  return () => node.removeEventListener("cancel", action.cancel);
                }}
                accept=".json"
                disabled={action.stage.type === "busy"}
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  e.target.value = "";
                  action.cancel();
                  if (file) restore(review, file);
                }}
              />
            </label>
            <Button
              variant="danger"
              disabled={(!idle && !deleting) || !review.attempts.length}
              onClick={(event) =>
                action.prompt({
                  trigger: event.currentTarget,
                  title: l.confirmClear,
                  detail: `${l.every} ${l.count} ${review.attempts.length} → 0`,
                  execute: review.clearReviewed,
                  success: l.done,
                })
              }
            >
              {l.clear}
            </Button>
          </>
        )}
      </section>
      {review && (
        <section className="panel stack">
          <label className="grid min-w-0 gap-2">
            {compare.task}
            <select
              className="min-w-0"
              disabled={action.stage.type === "busy"}
              value={task}
              onChange={(e) => {
                scope();
                setTask(e.target.value);
              }}
            >
              <option value="">{l.all}</option>
              <option value="gain">{compare.gain}</option>
              {differences.map((d) => (
                <option key={d} value={d}>
                  {compare.pitch} · {d} {t("音分")}
                </option>
              ))}
            </select>
          </label>
          <label className="grid gap-2">
            {compare.mode}
            <select
              disabled={action.stage.type === "busy"}
              value={mode}
              onChange={(e) => {
                scope();
                setMode(e.target.value);
              }}
            >
              <option value="">{l.all}</option>
              <option value="practice">{t("练习")}</option>
              <option value="assessment">{t("测评")}</option>
            </select>
          </label>
          <small>
            {compare.wilson} {compare.limits} {compare.pitchHint} {compare.gainHint}{" "}
            {compare.notice}
          </small>
          {!rows.length && <p>{l.empty}</p>}
          {rows.map((entry) => {
            const { row } = entry;
            const id = row.attemptId;
            return (
              <article key={id} className="border-t border-[var(--rule)] pt-4">
                <Summary entry={entry} />
                <div className="line flex-wrap">
                  <label className="flex items-center min-h-11 gap-2">
                    <input
                      type="checkbox"
                      aria-label={`${l.selected} ${id}`}
                      disabled={action.stage.type === "busy"}
                      checked={selection.includes(id)}
                      onChange={(e) => {
                        action.cancel();
                        select(
                          e.target.checked
                            ? [...selection, id]
                            : selection.filter((value) => value !== id),
                        );
                      }}
                    />
                    {l.selected}
                  </label>
                  <Button
                    variant="danger"
                    disabled={!idle && !deleting}
                    onClick={(event) =>
                      action.prompt({
                        trigger: event.currentTarget,
                        title: l.confirmRemove,
                        detail: `${l.one} ${identity(row)}`,
                        execute: (signal) => review.deleteReviewed(id, signal),
                        success: l.done,
                      })
                    }
                  >
                    {l.remove}
                  </Button>
                </div>
              </article>
            );
          })}
        </section>
      )}
    </div>
  );
}

export function LocalResults() {
  const { settings } = useData();
  return <Records key={settings.volume} />;
}
