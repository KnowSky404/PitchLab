import { useCallback, useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { audio } from "../audio/engine";
import type { ToneEvent } from "../audio/toneSchedule";

export type Block = Readonly<{
  volume: number;
  phase: "playing" | "ready" | "feedback" | "done";
  index: number;
  prompts: readonly (readonly ToneEvent[])[];
}>;
export type Rules<B extends Block, C> = {
  readonly finishMs?: number;
  start: (volume: number, word: () => number) => B;
  ended: (block: B) => B;
  playMore: (block: B) => B;
  answer: (block: B, choice: C) => B;
};
type Screen<B extends Block> =
  { kind: "setup"; error?: boolean; unanswered?: number } | { kind: "practice"; block: B };
const word = () => crypto.getRandomValues(new Uint32Array(1))[0];

export function useListeningPractice<B extends Block, C>(rules: Rules<B, C>, volume: number) {
  const [screen, set] = useState<Screen<B>>({ kind: "setup" });
  const live = useRef(screen);
  const observer = useRef<ReturnType<typeof audio.observePlayback> | null>(null);
  const release = useCallback(() => {
    observer.current?.dispose();
    observer.current = null;
    audio.stop();
  }, []);
  const show = useCallback((next: Screen<B>) => {
    live.current = next;
    set(next);
  }, []);
  const reset = useCallback(
    (error = false) => {
      const current = live.current;
      let unanswered: number | undefined;
      if (current.kind === "practice" && current.block.phase !== "done") {
        const b = current.block;
        unanswered = b.prompts.length - b.index - Number(b.phase === "feedback");
      }
      show({ kind: "setup", error, unanswered });
      release();
    },
    [release, show],
  );

  useLayoutEffect(() => {
    function hide() {
      if (document.hidden && live.current.kind === "practice") flushSync(() => reset());
    }
    function leave() {
      flushSync(() => reset());
    }
    document.addEventListener("visibilitychange", hide);
    window.addEventListener("pagehide", leave);
    return () => {
      document.removeEventListener("visibilitychange", hide);
      window.removeEventListener("pagehide", leave);
      if (live.current.kind === "practice") live.current = { kind: "setup" };
      release();
    };
  }, [reset, release]);
  useLayoutEffect(() => {
    const s = live.current;
    if (s.kind === "practice" && s.block.volume !== volume) reset();
  }, [reset, volume]);

  async function play() {
    if (screen !== live.current || document.hidden) return;
    let token: Screen<B> = screen;
    try {
      const fresh = screen.kind === "setup" || screen.block.phase === "done";
      if (!fresh && !observer.current?.running()) return reset(true);
      const block = fresh ? rules.start(volume, word) : rules.playMore(screen.block);
      token = { kind: "practice", block };
      show(token);
      const outcome = await audio.playSchedule(
        block.prompts[block.index],
        block.volume,
        rules.finishMs,
      );
      if (live.current !== token) return;
      if (outcome !== "ended" || document.hidden) return reset(true);
      if (!observer.current) {
        const current = audio.observePlayback(() => {
          if (observer.current === current) reset(true);
        });
        observer.current = current;
      }
      if (!observer.current.running()) return reset(true);
      show({ kind: "practice", block: rules.ended(block) });
    } catch {
      if (live.current === token) reset(true);
    }
  }
  function choose(choice: C) {
    if (screen !== live.current || screen.kind !== "practice" || screen.block.phase !== "ready")
      return;
    if (document.hidden || !observer.current?.running()) return reset(true);
    const block = rules.answer(screen.block, choice);
    show({ kind: "practice", block });
    if (block.phase === "done") release();
  }
  return { screen, play, choose, stop: () => reset() };
}
