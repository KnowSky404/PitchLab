import { useCallback, useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { completedComparison } from "../storage/exercises/comparisons";
import type { Attempt } from "../storage/exercises/format";
import { audio } from "../audio/engine";
import {
  answer,
  demo,
  ended,
  playMore,
  start,
  type Choice,
  type Round,
  type Task,
} from "../domain/training/comparison";
import type { Mode } from "../domain/training/protocol";

type State =
  | { kind: "setup"; missing?: number; error?: boolean }
  | { kind: "demo"; volume: number; example: Parameters<typeof demo>[0] }
  | { kind: "block"; round: Round; snapshot?: Attempt };
const randomWord = () => crypto.getRandomValues(new Uint32Array(1))[0];

export function useComparison(volume: number) {
  const [state, set] = useState<State>({ kind: "setup" });
  // The exact object identifies one transition, including pending unlock and replay.
  const live = useRef(state);
  const clock = useRef({ startedAt: "", startMs: 0 });
  const observer = useRef<ReturnType<typeof audio.observePlayback> | undefined>(undefined);
  const retire = useCallback(() => {
    observer.current?.dispose();
    observer.current = undefined;
    audio.stop();
  }, []);
  function commit(next: State) {
    live.current = next;
    set(next);
  }
  const interrupt = useCallback(
    (error = false) => {
      const s = live.current;
      if (s.kind === "setup" || (s.kind === "block" && s.round.phase === "done")) return;
      const next: State = {
        kind: "setup",
        error,
        missing: s.kind === "block" ? s.round.pairs.length - s.round.answers.length : undefined,
      };
      live.current = next;
      retire();
      set(next);
    },
    [retire],
  );
  useLayoutEffect(() => {
    const hide = () => {
      if (document.hidden) interrupt();
    };
    // Clear completed results before a back/forward cache snapshot is frozen.
    const leave = () =>
      flushSync(() => {
        const s = live.current;
        if (s.kind === "block" && s.round.phase === "done") {
          live.current = { kind: "setup" };
          set(live.current);
        } else interrupt();
      });
    window.addEventListener("pagehide", leave);
    document.addEventListener("visibilitychange", hide);
    return () => {
      window.removeEventListener("pagehide", leave);
      document.removeEventListener("visibilitychange", hide);
      if (live.current.kind !== "setup") live.current = { kind: "setup" };
      retire();
    };
  }, [interrupt, retire]);
  useLayoutEffect(() => {
    const s = live.current;
    if (
      (s.kind === "block" && volume !== s.round.volume) ||
      (s.kind === "demo" && volume !== s.volume)
    )
      interrupt();
  }, [volume, interrupt]);

  async function play(make: () => Exclude<State, { kind: "setup" }>) {
    if (document.hidden || live.current !== state) return;
    try {
      if (observer.current && !observer.current.running()) return interrupt(true);
      const pending = make();
      commit(pending);
      const events =
        pending.kind === "demo"
          ? demo(pending.example)
          : pending.round.pairs[pending.round.answers.length];
      const result = await audio.playSchedule(events, volume);
      if (live.current !== pending) return;
      if (result !== "ended" || document.hidden) return interrupt(true);
      if (pending.kind === "demo") return commit({ kind: "setup" });
      observer.current ??= audio.observePlayback(() => interrupt(true));
      if (!observer.current.running()) return interrupt(true);
      commit({ kind: "block", round: ended(pending.round, performance.now()) });
    } catch {
      if (live.current.kind === "setup") commit({ kind: "setup", error: true });
      else interrupt(true);
    }
  }
  function choose(choice: Choice) {
    if (state !== live.current || state.kind !== "block" || state.round.phase !== "answer") return;
    if (document.hidden || !observer.current?.running()) return interrupt(true);
    try {
      const round = answer(state.round, choice, performance.now());
      if (round.phase !== "done") return commit({ kind: "block", round });
      const sampleRateHz = observer.current.sampleRateHz;
      retire();
      let snapshot: Attempt | undefined;
      try {
        if (sampleRateHz !== undefined)
          snapshot = completedComparison(round, {
            ...clock.current,
            endedAt: new Date().toISOString(),
            sampleRateHz,
            attemptId: crypto.randomUUID(),
          });
      } catch {
        // Storage eligibility must never alter a completed listening result.
      }
      commit({ kind: "block", round, snapshot });
    } catch {
      interrupt(true);
    }
  }
  return {
    state,
    choose,
    stop: () => interrupt(),
    reset: () => commit({ kind: "setup" }),
    begin: (task: Task, mode: Mode) =>
      play(() => {
        clock.current = { startedAt: new Date().toISOString(), startMs: performance.now() };
        return { kind: "block", round: start(task, mode, volume, randomWord) };
      }),
    listen: (example: Parameters<typeof demo>[0]) =>
      play(() => ({ kind: "demo", example, volume })),
    more: () =>
      state.kind === "block" && play(() => ({ kind: "block", round: playMore(state.round) })),
  };
}
