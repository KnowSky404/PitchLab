import { useCallback, useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { audio } from "../audio/engine";
import {
  start,
  preview,
  answer,
  ended,
  playMore,
  type NoteSet,
  type Pitch,
  type Round,
  type Target,
} from "../domain/training/guidedNotes";
import type { Mode } from "../domain/training/protocol";

type Active = { kind: "preview"; pitch: Pitch; volume: number } | { kind: "block"; round: Round };
type Screen = Active | { kind: "setup"; error?: boolean; unanswered?: number };
const word = () => crypto.getRandomValues(new Uint32Array(1))[0];

export function useGuidedNotes(volume: number) {
  const [screen, set] = useState<Screen>({ kind: "setup" });
  const live = useRef(screen);
  const watcher = useRef<ReturnType<typeof audio.observePlayback> | null>(null);
  const release = useCallback(() => {
    watcher.current?.dispose();
    watcher.current = null;
    audio.stop();
  }, []);
  const show = useCallback((next: Screen) => {
    live.current = next;
    set(next);
  }, []);
  const reset = useCallback(
    (error = false) => {
      const old = live.current;
      const unfinished = old.kind === "block" && old.round.phase !== "done" ? old.round : null;
      show({
        kind: "setup",
        error,
        unanswered: unfinished ? unfinished.pairs.length - unfinished.answers.length : undefined,
      });
      release();
    },
    [release, show],
  );

  useLayoutEffect(() => {
    function hide() {
      if (document.hidden && live.current.kind !== "setup") flushSync(() => reset());
    }
    function leave() {
      flushSync(() => reset());
    }
    window.addEventListener("pagehide", leave);
    document.addEventListener("visibilitychange", hide);
    return () => {
      window.removeEventListener("pagehide", leave);
      document.removeEventListener("visibilitychange", hide);
      if (live.current.kind !== "setup") live.current = { kind: "setup" };
      release();
    };
  }, [release, reset]);
  useLayoutEffect(() => {
    const s = live.current;
    if (
      (s.kind === "preview" && volume !== s.volume) ||
      (s.kind === "block" && volume !== s.round.volume)
    )
      reset();
  }, [volume, reset]);

  async function play(set: NoteSet, action: Pitch | Mode | "more") {
    if (document.hidden || screen !== live.current) return;
    let pending: Screen = screen;
    try {
      if (action === "more") {
        if (screen.kind !== "block") return;
        if (!watcher.current?.running()) return reset(true);
        pending = { kind: "block", round: playMore(screen.round) };
      } else {
        if (
          screen.kind !== "setup" &&
          !(
            screen.kind === "block" &&
            screen.round.phase === "done" &&
            action === screen.round.mode
          )
        )
          return;
        pending =
          typeof action === "number"
            ? { kind: "preview", pitch: action, volume }
            : { kind: "block", round: start(set, action, volume, word) };
      }
      show(pending);
      const events =
        pending.kind === "preview"
          ? preview(set, pending.pitch)
          : pending.round.pairs[pending.round.answers.length];
      const result = await audio.playSchedule(events, volume);
      // A stop, unmount or newer gesture invalidates both resolution and failure.
      if (live.current !== pending) return;
      if (result !== "ended" || document.hidden) return reset(true);
      if (pending.kind === "preview") return show({ kind: "setup" });
      if (!watcher.current) {
        const observer = audio.observePlayback(() => {
          if (watcher.current === observer) reset(true);
        });
        watcher.current = observer;
      }
      if (!watcher.current.running()) return reset(true);
      show({ kind: "block", round: ended(pending.round) });
    } catch {
      if (live.current === pending) reset(true);
    }
  }
  function choose(choice: Target) {
    if (screen !== live.current || screen.kind !== "block" || screen.round.phase !== "ready")
      return;
    if (document.hidden || !watcher.current?.running()) return reset(true);
    const round = answer(screen.round, choice);
    show({ kind: "block", round });
    if (round.phase === "done") release();
  }
  return { screen, play, choose, stop: () => reset() };
}
