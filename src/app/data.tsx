import { t } from "../i18n/locale";
import {
  useCallback,
  createContext,
  useContext,
  useEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import type { TrainingRecord as Session } from "../storage/schema";
import { repository } from "../storage";
import type { Settings } from "../storage/schema";
const db = repository("pitchlab", () =>
  window.alert(t("请关闭其他 PitchLab 标签页后刷新，以升级数据库。")),
);
type Data = Awaited<ReturnType<typeof db.load>>;
type DirectionSave =
  | { sessionId: string; state: "saved" | "refresh-failed" }
  | { sessionId: string; state: "failed"; message: string };
interface Store extends Data {
  directionSave?: DirectionSave;
  configure: (patch: Partial<Settings>) => void;
  save: (s: Session) => void;
  remove: (id?: string) => void;
  snapshot: typeof db.snapshot;
  restore: typeof db.restore;
  download: () => void;
  importJSON: (input: unknown) => Promise<void>;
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
export function Provider({ children }: { children: ReactNode }) {
  const [data, set] = useState<Data>();
  const [error, report] = useState("");
  const [directionSave, setDirectionSave] = useState<DirectionSave>();
  const latestWrite = useRef<Promise<void> | undefined>(undefined);
  const latestRefresh = useRef<Promise<Data> | undefined>(undefined);
  const fail = useCallback((e: unknown) => report(storageError(e)), []);
  useEffect(() => {
    void db.load().then(set).catch(fail);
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
  if (!data)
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
  function update(work: Promise<unknown>) {
    void work
      .then(() => db.load())
      .then(set)
      .catch(fail);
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

    // A previous round can still refresh history, but cannot replace a newer read or save outcome.
    const refresh = db.load();
    latestRefresh.current = refresh;
    try {
      const next = await refresh;
      if (latestRefresh.current === refresh) set(next);
    } catch {
      if (latestWrite.current === write) setDirectionSave({ sessionId, state: "refresh-failed" });
    }
  }
  const store: Store = {
    directionSave,
    ...data,
    error,
    save(session) {
      const write = db.save(session);
      if (session.module === "direction") void trackDirection(session, write);
      else if (session.status === "incomplete") void write.catch(fail);
      else update(write);
    },
    configure(patch) {
      const settings = { ...data.settings, ...patch };
      set({ ...data, settings });
      void db.configure(settings).catch(fail);
    },
    remove(id) {
      if (
        window.confirm(
          id
            ? t("确定删除这次训练记录？此操作无法撤销。")
            : t("确定清空所有本机训练记录？此操作无法撤销，设置将保留。"),
        )
      )
        update(db.remove(id));
    },
    snapshot: () => db.snapshot(),
    async restore(input) {
      await db.restore(input);
      set(await db.load());
    },
    async importJSON(input) {
      await db.importJSON(input);
      set(await db.load());
    },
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
  return (
    <Context.Provider value={store}>
      {error && <div role="alert">{error}</div>}
      {data.skipped > 0 && (
        <div role="alert">
          {t("有")} {data.skipped} {t("条记录无法验证，已从统计和导出中排除。")}
        </div>
      )}
      {children}
    </Context.Provider>
  );
}
