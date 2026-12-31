import { t, tr } from "../i18n/locale";
import {
  useCallback,
  createContext,
  useContext,
  useEffect,
  useEffectEvent,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { useLocation, useMatch } from "react-router";
import type { TrainingRecord as Session } from "../storage/schema";
import { repository } from "../storage";
import type { Settings } from "../storage/schema";
const db = repository("pitchlab", () =>
  window.alert(t("请关闭其他 PitchLab 标签页后刷新，以升级数据库。")),
);
type Review = Awaited<ReturnType<typeof db.review>>;
type Data = Review["data"];
type SyncRestore = "saving" | "refreshing" | "failed" | "unverified" | "complete" | "shared";
function retireSuccess(state?: SyncRestore) {
  return state === "complete" || state === "shared" ? undefined : state;
}
type DirectionSave =
  | { sessionId: string; state: "saved" | "refresh-failed" }
  | { sessionId: string; state: "failed"; message: string };
interface Store extends Data {
  readonly historyWarning: "pending" | "unverified" | undefined;
  verifyHistory: () => Promise<boolean>;
  directionSave?: DirectionSave;
  dismissDirectionWarning: () => void;
  configure: (patch: Partial<Settings>) => void;
  save: (s: Session) => void;
  remove: (id?: string) => void;
  downloadArchive?: () => void;
  directionSnapshot: typeof db.directionSnapshot;
  confirmDirection: typeof db.confirmDirection;
  snapshot: typeof db.snapshot;
  restore: typeof db.restore;
  syncRestore?: SyncRestore;
  resetSyncRestore: () => void;
  download: () => void;
  historyImport: ReturnType<typeof useHistoryImport>;
  error: string;
}
function storageError(e: unknown) {
  return e instanceof DOMException && e.name === "VersionError"
    ? t("数据库版本较新，请更新应用。")
    : e instanceof DOMException && e.name === "QuotaExceededError"
      ? t("本机存储空间不足，记录未保存。请释放空间后重试。")
      : t("本机数据库读写失败，最新更改可能未保存。请检查浏览器存储权限并刷新。");
}
const Context = createContext<Store | null>(null);
export function useData() {
  const data = useContext(Context);
  if (!data) throw new Error("Missing store");
  return data;
}

// Keep the lock across History remounts. A read can be discarded, but once
// handed to IndexedDB the transaction must finish before another import.
function useHistoryImport(write: (input: unknown) => Promise<void>, refresh: () => Promise<void>) {
  const [state, setState] = useState<
    "idle" | "reading" | "saving" | "cancelled" | "failed" | "complete" | "refresh-failed"
  >("idle");
  const active = useRef<{ saving: boolean } | undefined>(undefined);
  const reset = useCallback(() => {
    if (!active.current) setState("idle");
  }, []);
  const cancelRead = useCallback(() => {
    if (!active.current || active.current.saving) return;
    active.current = undefined;
    setState("cancelled");
  }, []);
  return {
    state,
    cancelRead,
    reset,
    async select(file?: File) {
      if (active.current) return;
      if (
        !file ||
        !window.confirm(
          tr("合并训练记录？设置不会改变。", "Merge sessions and keep current settings?"),
        )
      ) {
        setState("cancelled");
        return;
      }
      const operation = { saving: false };
      active.current = operation;
      setState("reading");
      try {
        const text = await file.text();
        if (active.current !== operation) return;
        const input = JSON.parse(text);
        operation.saving = true;
        setState("saving");
        await write(input);
      } catch {
        if (active.current !== operation) return;
        active.current = undefined;
        setState("failed");
        return;
      }
      try {
        await refresh();
        setState("complete");
      } catch {
        setState("refresh-failed");
      } finally {
        active.current = undefined;
      }
    },
  };
}

export function Provider({ children }: { children: ReactNode }) {
  const [review, set] = useState<Review>();
  const data = review?.data;
  const [notice, setNotice] = useState("");
  const [refreshing, setRefreshing] = useState(false);
  const [unverifiedHistory, setUnverifiedHistory] = useState(false);
  const [archiveError, setArchiveError] = useState(false);
  const [error, report] = useState("");
  const [directionSave, setDirectionSave] = useState<DirectionSave>();
  const [dismissed, setDismissed] = useState<DirectionSave>();
  const [mutations, setMutations] = useState(0);
  const channel = useRef<BroadcastChannel | undefined>(undefined);
  const checking = useRef<symbol | undefined>(undefined);
  const backup = useRef<symbol | undefined>(undefined);
  const restoring = useRef<{ deleted: boolean } | undefined>(undefined);
  const [syncRestore, setSyncRestore] = useState<SyncRestore>();
  const historyImport = useHistoryImport(
    (input) => mutate(() => db.importJSON(input)),
    refreshImportedHistory,
  );
  useEffect(() => {
    function invalidate() {
      checking.current = undefined;
      backup.current = undefined;
      setSyncRestore(retireSuccess);
      setUnverifiedHistory(true);
    }
    function transition(event: PageTransitionEvent) {
      checking.current = undefined;
      backup.current = undefined;
      if (event.persisted) invalidate();
    }
    window.addEventListener("pagehide", transition);
    window.addEventListener("pageshow", transition);
    // Share only an invalidation signal. Export always rechecks IndexedDB,
    // including for older tabs and browsers without BroadcastChannel.
    try {
      channel.current = new BroadcastChannel("pitchlab-history");
      channel.current.onmessage = invalidate;
    } catch {
      // A restricted context may disallow cross-tab notifications.
    }
    return () => {
      window.removeEventListener("pagehide", transition);
      window.removeEventListener("pageshow", transition);
      channel.current?.close();
      channel.current = undefined;
    };
  }, []);
  // Retire only the outcome already shown on the page we left. A pending write
  // can still surface its own warning on the destination, even in the same render.
  const { pathname } = useLocation();
  const previous = useRef({ pathname, directionSave });
  useLayoutEffect(() => {
    if (previous.current.pathname !== pathname) setDismissed(previous.current.directionSave);
    previous.current = { pathname, directionSave };
  }, [pathname, directionSave]);
  const latestWrite = useRef<Promise<void> | undefined>(undefined);
  const latestRefresh = useRef<Promise<Review> | undefined>(undefined);
  const latestSelection = useRef<Settings | undefined>(undefined);
  const historyRoute = !!useMatch("/history");
  const visit = useRef(0);
  // Coalesce returns during a read into one fresh snapshot. Keep the same
  // promise for import waiters, and never restart a superseded read.
  const readCurrent = useCallback(() => {
    async function read(): Promise<Review> {
      const started = visit.current;
      const next = await db.review();
      if (started !== visit.current && latestRefresh.current === pending) return read();
      return next;
    }
    const pending = read();
    latestRefresh.current = pending;
    return pending;
  }, []);
  // Older clients may not signal changes. Verify on return without
  // superseding a pending refresh or changing this tab's preferences.
  const recheck = useEffectEvent(() => {
    visit.current++;
    if (!review || mutations || refreshing || unverifiedHistory || notice || error) return;
    void refreshHistory(false).catch(() => {
      // The failed read already latched the reload notice.
    });
  });
  useLayoutEffect(() => {
    backup.current = undefined;
    if (pathname !== "/" && !historyRoute) return;
    recheck();
    const focus = () => recheck();
    window.addEventListener("focus", focus);
    return () => window.removeEventListener("focus", focus);
  }, [pathname, historyRoute]);
  const fail = useCallback((e: unknown) => report(storageError(e)), []);
  useEffect(() => {
    let active = true;
    void readCurrent().then(
      (next) => {
        if (active) set(next);
      },
      (error) => {
        if (active) fail(error);
      },
    );
    return () => {
      active = false;
    };
  }, [fail, readCurrent]);
  useEffect(() => {
    const media = matchMedia("(prefers-color-scheme: dark)");
    const apply = () => {
      const theme = data?.settings.theme ?? "system";
      document.documentElement.dataset.theme =
        theme === "system" ? (media.matches ? "dark" : "light") : theme;
    };
    apply();
    media.addEventListener("change", apply);
    return () => media.removeEventListener("change", apply);
  }, [data?.settings.theme]);
  if (!data || !review)
    return (
      <main>
        {error || t("正在读取本机记录…")}
        {error && (
          <button type="button" onClick={() => location.reload()}>
            {t("重新加载")}
          </button>
        )}
      </main>
    );
  async function mutate(write: () => Promise<void>) {
    checking.current = undefined;
    backup.current = undefined;
    setMutations((count) => count + 1);
    try {
      await write();
    } finally {
      setMutations((count) => count - 1);
    }
  }
  // A committed change makes the old snapshot unsuitable for display. Only
  // the newest read can publish a snapshot. A failed read requires reload,
  // independent of transient save outcomes, notices and subsequent actions.
  function refreshAfterCommit() {
    backup.current = undefined;
    try {
      channel.current?.postMessage(null);
    } catch {
      // Notification failure must not skip local refresh after a commit.
    }
    return refreshHistory(true);
  }
  async function refreshHistory(afterCommit: boolean) {
    checking.current = undefined;
    setSyncRestore(retireSuccess);
    const selectionAtRead = latestSelection.current;
    const refresh = readCurrent();
    setRefreshing(true);
    try {
      const next = await refresh;
      if (latestRefresh.current !== refresh) return;
      // The review also contains preferences. Preserve any newer local choice.
      const settings =
        latestSelection.current !== selectionAtRead
          ? latestSelection.current
          : afterCommit
            ? undefined
            : data?.settings;
      set(settings ? { ...next, data: { ...next.data, settings } } : next);
    } catch (e) {
      setUnverifiedHistory(true);
      throw e;
    } finally {
      if (latestRefresh.current === refresh) setRefreshing(false);
    }
  }
  // A newer commit can supersede our review while History is unmounted.
  // The newer review already has its publisher attached. Follow it without
  // issuing another read or letting a discarded snapshot unlock the picker.
  async function refreshImportedHistory() {
    let pending: Promise<unknown> = refreshAfterCommit();
    while (true) {
      const current = latestRefresh.current;
      try {
        await pending;
      } catch (error) {
        if (current === latestRefresh.current) throw error;
      }
      const newer = latestRefresh.current;
      if (!newer || newer === current) return;
      pending = newer;
    }
  }
  // Settings can unmount during a local transaction. Retain only its phase
  // here, never credentials, a destination or the downloaded backup.
  async function commitRestore(write: () => Promise<void>, done: "complete" | "shared") {
    if (restoring.current) return;
    const operation = { deleted: false };
    restoring.current = operation;
    setSyncRestore("saving");
    try {
      await mutate(write);
    } catch (error) {
      restoring.current = undefined;
      setSyncRestore("failed");
      throw error;
    }
    setSyncRestore("refreshing");
    try {
      await refreshImportedHistory();
      setSyncRestore(done);
    } catch {
      setSyncRestore("unverified");
    } finally {
      // An intervening deletion can retire the result but must not unlock
      // another download while the previous review is still in flight.
      if (operation.deleted) setSyncRestore(undefined);
      restoring.current = undefined;
    }
  }
  async function trackDirection({ sessionId, status }: Session, write: Promise<void>) {
    latestWrite.current = write;
    setDirectionSave(undefined);
    try {
      await write;
    } catch (e) {
      if (latestWrite.current === write)
        setDirectionSave({ sessionId, state: "failed", message: storageError(e) });
      return;
    }
    if (status === "incomplete") return;
    if (latestWrite.current === write) setDirectionSave({ sessionId, state: "saved" });

    try {
      await refreshAfterCommit();
    } catch {
      if (latestWrite.current === write) setDirectionSave({ sessionId, state: "refresh-failed" });
    }
  }
  const historyWarning =
    unverifiedHistory || notice || error
      ? "unverified"
      : refreshing || mutations
        ? "pending"
        : undefined;
  const store: Store = {
    historyWarning,
    async verifyHistory() {
      if (historyWarning || checking.current) return false;
      const token = Symbol();
      checking.current = token;
      const valid = await review.sessionsCurrent().catch(() => false);
      if (checking.current !== token) return false;
      checking.current = undefined;
      if (!valid) setUnverifiedHistory(true);
      return valid;
    },
    directionSave,
    dismissDirectionWarning: () => setDismissed(directionSave),
    ...data,
    // Withhold the snapshot from all history consumers, including previous
    // vocal settings. Full backup and restore use their own database reads.
    ...(historyWarning && { sessions: [], exchanged: undefined, skipped: 0 }),
    error,
    save(session) {
      const write = db.save(session);
      if (session.module === "direction") void trackDirection(session, write);
      else if (session.status === "incomplete") void write.catch(fail);
      else void write.then(refreshAfterCommit).catch(fail);
    },
    configure(patch) {
      const settings = { ...data.settings, ...patch };
      latestSelection.current = settings;
      set((current) => current && { ...current, data: { ...current.data, settings } });
      void db.configure(settings).catch(fail);
    },
    async remove(id) {
      const prompt =
        id === undefined
          ? tr(
              "清空普通训练记录及跨平台归档？保留单独的音高与振幅记录。保留设置，不影响远端。此操作无法撤销。",
              "Clear regular training and the shared archive? Separate pitch and amplitude records will remain. Settings and remote files stay unchanged. This cannot be undone.",
            )
          : tr(
              "删除此 Web 记录和跨平台归档中完全相同的副本？不影响远端。此操作无法撤销。",
              "Delete this Web record and any identical local shared copy? Remote files stay unchanged. This cannot be undone.",
            );
      if (!window.confirm(prompt)) return;
      setNotice("");
      try {
        await mutate(() => review.removeReviewed(id));
        if (restoring.current) restoring.current.deleted = true;
        else setSyncRestore(undefined);
      } catch {
        setNotice(
          tr(
            "删除未完成。记录可能已变化、冲突或无法读取。请重新加载并核对记录，在设置中分别备份 Web JSON 和跨平台原件。请勿清除浏览器数据。",
            "Deletion did not complete. Records may have changed, conflict or be unreadable. Reload and review them. Back up Web JSON and the original shared archive separately in Settings. Keep browser data intact.",
          ),
        );
        return;
      }
      try {
        await refreshAfterCommit();
      } catch {
        setNotice(
          tr(
            "删除已提交，但列表刷新失败。请重新加载页面。",
            "Deletion committed, but the list could not refresh. Reload the page.",
          ),
        );
      }
    },
    downloadArchive: review.archivePresent
      ? async () => {
          setArchiveError(false);
          try {
            const bytes = await review.originalArchive();
            const url = URL.createObjectURL(
              new Blob([bytes], { type: "application/octet-stream" }),
            );
            const link = document.createElement("a");
            link.href = url;
            link.download = "pitchlab-direction-original.bin";
            link.click();
            setTimeout(() => URL.revokeObjectURL(url), 10000);
          } catch {
            setArchiveError(true);
          }
        }
      : undefined,
    directionSnapshot: () => db.directionSnapshot(),
    async confirmDirection(...args) {
      if (args[2]) return commitRestore(() => db.confirmDirection(...args), "shared");
      await db.confirmDirection(...args);
    },
    snapshot: () => db.snapshot(),
    restore: (input) => commitRestore(() => db.restore(input), "complete"),
    syncRestore,
    resetSyncRestore() {
      if (!restoring.current) setSyncRestore(undefined);
    },
    historyImport,
    download() {
      const token = Symbol();
      backup.current = token;
      void db
        .export()
        .then((json) => {
          if (backup.current !== token) return;
          const url = URL.createObjectURL(new Blob([json], { type: "application/json" }));
          const a = document.createElement("a");
          a.href = url;
          a.download = `pitchlab-v${JSON.parse(json).exportVersion}.json`;
          a.click();
          setTimeout(() => URL.revokeObjectURL(url), 10000);
        })
        .catch((error) => {
          if (backup.current === token) fail(error);
        });
    },
  };
  const warning =
    directionSave?.state === "failed"
      ? directionSave.message
      : directionSave?.state === "refresh-failed"
        ? t("记录已保存，但训练记录刷新失败。请重新加载页面。")
        : undefined;
  return (
    <Context.Provider value={store}>
      {error && <div role="alert">{error}</div>}
      {notice && <div role="alert">{notice}</div>}
      {archiveError && (
        <div role="alert">
          {tr(
            "无法无损下载跨平台原件。请保留浏览器数据，重新加载后检查归档。",
            "Cannot download the original archive losslessly. Keep browser data intact and reload to check the archive.",
          )}
        </div>
      )}
      {warning && dismissed !== directionSave && (
        <div role="alert" className="direction-warning">
          {t("音高辨别 ·")} {warning}{" "}
          <button type="button" className="text-link" onClick={store.dismissDirectionWarning}>
            {t("关闭提示")}
          </button>
        </div>
      )}
      {!historyWarning && data.skipped > 0 && (
        <div role="alert">
          {t("有")} {data.skipped} {t("条记录无法验证，已从统计和导出中排除。")}
        </div>
      )}
      {children}
    </Context.Provider>
  );
}
