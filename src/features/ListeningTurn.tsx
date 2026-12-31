import { useLayoutEffect, useRef, type ReactNode } from "react";
import { Button } from "../components/Button";
import { t, tr } from "../i18n/locale";

type Turn<C extends string | number> = {
  conditions: ReactNode;
  ready: boolean;
  options: readonly C[];
  label: (option: C) => string;
  choose: (option: C) => void;
  feedback: ReactNode;
  replay?: { count: number; limit: number };
  play: () => void;
  stop: () => void;
  stopLabel: string;
  safety?: string;
  stacked?: boolean;
};

// Only the owning exercise can enable answers, supply feedback or offer replay.
// No timer, prompt data or answer key is needed by this view.
export function ListeningTurn<C extends string | number>({
  conditions,
  ready,
  options,
  label,
  choose,
  feedback,
  replay,
  play,
  stop,
  stopLabel,
  safety,
  stacked,
}: Turn<C>) {
  const status = useRef<HTMLDivElement>(null);
  const answered = !!feedback;
  useLayoutEffect(() => {
    // Only move focus when the initiating control retires, never on a late audio callback.
    if (ready && !answered) return;
    if (document.hasFocus() && document.activeElement === document.body) status.current?.focus();
  }, [answered, ready]);

  return (
    <>
      <div className="turn-info">
        <small>{conditions}</small>
        <div
          role={answered ? undefined : "status"}
          tabIndex={answered ? undefined : -1}
          ref={answered ? undefined : status}
        >
          {answered ? t("已作答") : ready ? t("播放完毕，请选择答案") : t("正在播放，请仔细听…")}
        </div>
      </div>
      <div className={stacked ? "answer-slots stacked" : "answer-slots"}>
        {options.map((option) =>
          answered ? (
            <span key={option} aria-hidden="true">
              {label(option)}
            </span>
          ) : (
            <Button
              key={option}
              variant="outline"
              disabled={!ready}
              onKeyDown={(event) => {
                if (event.repeat && (event.key === "Enter" || event.key === " "))
                  event.preventDefault();
              }}
              onClick={() => choose(option)}
            >
              {label(option)}
            </Button>
          ),
        )}
      </div>
      {answered && (
        <div className="turn-feedback" role="status" ref={status} tabIndex={-1}>
          {feedback}
        </div>
      )}
      <div className="turn-actions">
        {answered ? (
          <Button key="next" onClick={play}>
            {t("播放下一题")}
          </Button>
        ) : (
          replay && (
            <Button
              key="replay"
              variant="outline"
              disabled={!ready || replay.count >= replay.limit}
              onClick={(event) => {
                // Replay stays mounted but becomes disabled. Hand off before the
                // browser drops focus and resumes Tab after the answer row.
                if (event.detail === 0 || document.activeElement === event.currentTarget)
                  status.current?.focus({ preventScroll: true });
                play();
              }}
            >
              {t("重播")} · {replay.count}/{replay.limit}
            </Button>
          )
        )}
        <Button key="stop" variant="ghost" onClick={stop}>
          {stopLabel}
        </Button>
      </div>
      {safety && <small>{safety}</small>}
    </>
  );
}

export function PracticeAgain({ play }: { play: () => void }) {
  return <Button onClick={play}>{tr("再练一组", "Practice again")}</Button>;
}
