import { flushSync } from "react-dom";
import { useCallback, useLayoutEffect, useRef, useState } from "react";
import { local } from "../i18n/localResults";

type Intent = {
  trigger?: HTMLButtonElement;
  title: string;
  detail: string;
  execute: (signal: AbortSignal) => Promise<unknown>;
  success: string;
};
type Stage =
  { type: "idle" } | { type: "busy" } | { type: "prompt"; intent: Intent; token: AbortController };
const channelName = "pitchlab-exercises";
export function useLocalAction(clear: () => void) {
  const [allowed, allow] = useState(false);
  const [stage, setStage] = useState<Stage>({ type: "idle" });
  const [message, show] = useState("");
  const [error, fail] = useState(false);
  const active = useRef<AbortController | null>(null);
  const peer = useRef<BroadcastChannel | null>(null);
  const permission = useRef(false);
  const revoke = useCallback(
    (notice = "", warning = false) => {
      active.current?.abort();
      active.current = null;
      permission.current = false;
      allow(false);
      setStage({ type: "idle" });
      clear();
      show(notice);
      fail(warning);
    },
    [clear],
  );

  useLayoutEffect(() => {
    function leave() {
      flushSync(() => revoke(local.revoked, true));
    }
    function hide() {
      if (document.hidden) leave();
    }
    let channel: BroadcastChannel | undefined;
    try {
      channel = new BroadcastChannel(channelName);
      peer.current = channel;
      channel.onmessage = () => revoke(local.stale, true);
    } catch {
      /* CAS protects writes even without BroadcastChannel. */
    }
    window.addEventListener("pagehide", leave);
    document.addEventListener("visibilitychange", hide);
    return () => {
      channel?.close();
      peer.current = null;
      permission.current = false;
      active.current?.abort();
      active.current = null;
      window.removeEventListener("pagehide", leave);
      document.removeEventListener("visibilitychange", hide);
    };
  }, [revoke]);

  function consent(value: boolean) {
    revoke();
    if (value && !document.hidden) {
      permission.current = true;
      allow(true);
    }
  }

  // Async reads return a continuation so stale completions never touch the UI or download a file.
  async function run(work: (signal: AbortSignal) => Promise<() => void>) {
    if (!permission.current || document.hidden || active.current) return;
    const token = new AbortController();
    active.current = token;
    setStage({ type: "busy" });
    show("");
    fail(false);
    try {
      const apply = await work(token.signal);
      if (active.current !== token) return;
      if (document.hidden) return revoke(local.revoked, true);
      active.current = null;
      setStage({ type: "idle" });
      apply();
    } catch {
      if (!token.signal.aborted) revoke(local.invalid, true);
    }
  }

  function prompt(intent: Intent) {
    if (!permission.current || document.hidden || active.current) return;
    const token = new AbortController();
    active.current = token;
    // Preserve the trigger position while a destructive preview floats above the list.
    if (!intent.trigger) show("");
    setStage({ type: "prompt", intent, token });
  }
  // A document event from a retired preview must never abort a newer prompt or write.
  const cancelPreview = useCallback((token: AbortController) => {
    if (active.current !== token) return false;
    active.current = null;
    token.abort();
    setStage({ type: "idle" });
    return true;
  }, []);
  function cancel() {
    active.current?.abort();
    active.current = null;
    setStage({ type: "idle" });
    show("");
  }
  // Bind the handler to the exact preview, consume before awaiting the transaction.
  async function confirm() {
    if (
      stage.type !== "prompt" ||
      active.current !== stage.token ||
      !permission.current ||
      document.hidden
    )
      return;
    const { intent } = stage;
    const write = new AbortController();
    active.current = write;
    setStage({ type: "busy" });
    try {
      await intent.execute(write.signal);
      if (active.current === write) revoke(intent.success);
      // Broadcast from our own receiver so we do not invalidate our own success.
      try {
        peer.current?.postMessage("changed");
      } catch {
        /* Advisory only. */
      }
    } catch {
      if (active.current === write) revoke(local.invalid, true);
    }
  }
  return {
    allowed,
    stage,
    message,
    error,
    consent,
    run,
    prompt,
    confirm,
    cancel,
    show,
    revoke,
    cancelPreview,
  };
}
