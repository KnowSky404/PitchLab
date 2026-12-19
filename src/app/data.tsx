import { t, tr } from "../i18n/locale";
import { useCallback, createContext, useContext, useEffect, useState, type ReactNode } from "react";
import type { TrainingRecord as Session } from "../storage/schema";
import { repository } from "../storage";
import type { Settings } from "../storage/schema";
const db = repository("pitchlab", () =>
  window.alert(t("请关闭其他 PitchLab 标签页后刷新，以升级数据库。")),
);
type Review = Awaited<ReturnType<typeof db.review>>;
type Data = Review["data"];
interface Store extends Data {
  configure: (patch: Partial<Settings>) => void;
  save: (s: Session) => void;
  remove: (id?: string) => void;
  downloadArchive?: () => void;
  directionSnapshot: typeof db.directionSnapshot;
  confirmDirection: typeof db.confirmDirection;
  snapshot: typeof db.snapshot;
  restore: typeof db.restore;
  download: () => void;
  importJSON: (input: unknown) => Promise<void>;
  error: string;
}
const Context = createContext<Store | null>(null);
export function useData() {
  const data = useContext(Context);
  if (!data) throw new Error("Missing store");
  return data;
}
export function Provider({ children }: { children: ReactNode }) {
  const [review, set] = useState<Review>();
  const data = review?.data;
  const [notice, setNotice] = useState("");
  const [archiveError, setArchiveError] = useState(false);
  const [error, report] = useState("");
  const fail = useCallback(
    (e: unknown) =>
      report(
        e instanceof DOMException && e.name === "VersionError"
          ? t("数据库版本较新，请更新应用。")
          : e instanceof DOMException && e.name === "QuotaExceededError"
            ? t("本机存储空间不足，记录未保存。请释放空间后重试。")
            : t("本机数据库读写失败，最新更改可能未保存。请检查浏览器存储权限并刷新。"),
      ),
    [],
  );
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
  function update(work: Promise<unknown>) {
    void work
      .then(() => db.review())
      .then(set)
      .catch(fail);
  }
  const store: Store = {
    ...data,
    error,
    save(session) {
      const write = db.save(session);
      if (session.status === "incomplete") void write.catch(fail);
      else update(write);
    },
    configure(patch) {
      const settings = { ...data.settings, ...patch };
      set({ ...review, data: { ...data, settings } });
      void db.configure(settings).catch(fail);
    },
    async remove(id) {
      const prompt =
        id === undefined
          ? tr(
              "清空本机全部 Web 记录及跨平台归档？保留设置，不影响远端。此操作无法撤销。",
              "Clear all local Web records and the shared archive? Settings and remote files stay unchanged. This cannot be undone.",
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
        set(await db.review());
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
      if (args[2]) set(await db.review());
    },
    snapshot: () => db.snapshot(),
    async restore(input) {
      await db.restore(input);
      set(await db.review());
    },
    async importJSON(input) {
      await db.importJSON(input);
      set(await db.review());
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
      {notice && <div role="alert">{notice}</div>}
      {archiveError && (
        <div role="alert">
          {tr(
            "无法无损下载跨平台原件。请保留浏览器数据，重新加载后检查归档。",
            "Cannot download the original archive losslessly. Keep browser data intact and reload to check the archive.",
          )}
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
