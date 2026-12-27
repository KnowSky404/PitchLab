import { t, tr } from "../i18n/locale";
import {
  useCallback,
  createContext,
  useContext,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { useLocation } from "react-router";
import type { TrainingRecord as Session } from "../storage/schema";
import { repository } from "../storage";
import type { Settings } from "../storage/schema";
const db = repository("pitchlab", () =>
  window.alert(t("请关闭其他 PitchLab 标签页后刷新，以升级数据库。")),
);
type Review = Awaited<ReturnType<typeof db.review>>;
type Data = Review["data"];
type DirectionSave =
  | { sessionId: string; state: "saved" | "refresh-failed" }
  | { sessionId: string; state: "failed"; message: string };
interface Store extends Data {
  readonly historyWarning: "pending" | "unverified" | undefined;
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
function useHistoryImport(refresh: () => Promise<void>) {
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
        await db.importJSON(input);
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
  const historyImport = useHistoryImport(refreshImportedHistory);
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
  const fail = useCallback((e: unknown) => report(storageError(e)), []);
  useEffect(() => {
    void db.review().then(set).catch(fail);
  }, [fail]);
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
  // A committed change makes the old snapshot unsuitable for advice. Only
  // the newest read can publish a snapshot. A failed read requires reload,
  // independent of transient save outcomes, notices and subsequent actions.
  async function refreshAfterCommit() {
    const selectionAtRead = latestSelection.current;
    const refresh = db.review();
    latestRefresh.current = refresh;
    setRefreshing(true);
    try {
      const next = await refresh;
      if (latestRefresh.current !== refresh) return;
      // The review also contains preferences. Preserve any newer local choice.
      const settings = latestSelection.current;
      set(
        settings && settings !== selectionAtRead
          ? { ...next, data: { ...next.data, settings } }
          : next,
      );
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
  const store: Store = {
    historyWarning:
      unverifiedHistory || notice || error ? "unverified" : refreshing ? "pending" : undefined,
    directionSave,
    dismissDirectionWarning: () => setDismissed(directionSave),
    ...data,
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
        await review.removeReviewed(id);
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
      await db.confirmDirection(...args);
      if (args[2]) await refreshAfterCommit();
    },
    snapshot: () => db.snapshot(),
    async restore(input) {
      await db.restore(input);
      await refreshAfterCommit();
    },
    historyImport,
    download() {
      void db
        .export()
        .then((json) => {
          const url = URL.createObjectURL(new Blob([json], { type: "application/json" }));
          const a = document.createElement("a");
          a.href = url;
          a.download = `pitchlab-v${JSON.parse(json).exportVersion}.json`;
          a.click();
          setTimeout(() => URL.revokeObjectURL(url), 10000);
        })
        .catch(fail);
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
        <div role="alert">
          {t("音高辨别 ·")} {warning}{" "}
          <button type="button" className="text-link" onClick={store.dismissDirectionWarning}>
            {t("关闭提示")}
          </button>
        </div>
      )}
      {data.skipped > 0 && (
        <div role="alert">
          {t("有")} {data.skipped} {t("条记录无法验证，已从统计和导出中排除。")}
        </div>
      )}
      {children}
    </Context.Provider>
  );
}
