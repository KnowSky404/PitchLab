import { local } from "../i18n/localResults";
import { t, tr } from "../i18n/locale";
import {
  StrictMode,
  lazy,
  Suspense,
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { createRoot } from "react-dom/client";
import { BrowserRouter, Link, NavLink, Navigate, Route, Routes, useLocation } from "react-router";
import {
  House,
  Mic,
  Activity,
  Target,
  Headphones,
  Music2,
  ChartNoAxesColumn,
  Settings as Cog,
  Volume2,
} from "lucide-react";
import { compare } from "../i18n/comparison";
import { Dashboard } from "../features/Dashboard";
import { Direction } from "../features/Direction";
import { Explorer } from "../features/Explorer";
import { History } from "../features/History";
import { Settings, Volume } from "../features/Settings";
import { Provider, useData } from "./data";
import { audio } from "../audio/engine";
import { stopPlaybackWhenLeaving } from "../audio/pageLifecycle";
import "../styles/app.css";
import { Monitor, Control, Matching } from "../features/Vocal";
import { modules } from "../i18n/vocal";
import { Button } from "../components/Button";

function subscribeConnectivity(update: () => void) {
  window.addEventListener("online", update);
  window.addEventListener("offline", update);
  return () => {
    window.removeEventListener("online", update);
    window.removeEventListener("offline", update);
  };
}

function LoadError() {
  const { pathname } = useLocation();
  const path = pathname.toLowerCase().replace(/\/+$/, "");
  const failure =
    path === "/comparisons"
      ? tr("记录页面加载失败。", "Records page failed to load. ")
      : tr("练习加载失败。", "Practice failed to load. ");
  const online = useSyncExternalStore(subscribeConnectivity, () => navigator.onLine);
  const [reloading, setReloading] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (document.hasFocus() && document.activeElement === document.body) heading.current?.focus();
  }, []);
  // Loaders cache failure. Only an explicit reload should replace the document.
  function retry() {
    if (reloading || !navigator.onLine) return;
    setReloading(true);
    window.location.reload();
  }
  return (
    <div className="narrow stack wrap-anywhere">
      <h1 tabIndex={-1} ref={heading}>
        {extraTitles[path] ?? tr("练习", "Practice")}
      </h1>
      <p role="alert" id="load-error">
        {failure}
        {online
          ? tr(
              "请检查网络连接，然后重新加载此页。",
              "Check your connection, then reload this page.",
            )
          : tr(
              "当前离线，联网后可重新加载此页。",
              "You’re offline. Reconnect to reload this page.",
            )}
      </p>
      <div className="flex flex-wrap gap-3">
        <Button
          type="button"
          disabled={!online || reloading}
          onClick={retry}
          aria-describedby="load-error"
        >
          {t("重新加载")}
        </Button>
        <Button asChild variant="outline">
          <Link to="/">{tr("返回概览", "Back to overview")}</Link>
        </Button>
      </div>
    </div>
  );
}
const Adaptive = lazy(() => import("../features/Adaptive").catch(() => ({ default: LoadError })));
const GuidedNotes = lazy(() =>
  import("../features/GuidedNotes").catch(() => ({ default: LoadError })),
);
const RelativeDistance = lazy(() =>
  import("../features/RelativeDistance").catch(() => ({ default: LoadError })),
);
const Intervals = lazy(() => import("../features/Intervals").catch(() => ({ default: LoadError })));
const Patterns = lazy(() => import("../features/Patterns").catch(() => ({ default: LoadError })));
const Beat = lazy(() => import("../features/Beat").catch(() => ({ default: LoadError })));
// One request for both pages. Show the new route immediately and avoid a
// second Suspense delay when moving from practice to the loaded records UI.
type ComparisonRoutes = typeof import("../features/ComparisonRoutes");
let comparisonRequest: Promise<ComparisonRoutes | null> | undefined;
function ComparisonPage({ records = false }: { records?: boolean }) {
  const [routes, setRoutes] = useState<ComparisonRoutes | null>();
  useEffect(() => {
    let active = true;
    comparisonRequest ??= import("../features/ComparisonRoutes").catch(() => null);
    void comparisonRequest.then((result) => {
      if (active) setRoutes(result);
    });
    return () => {
      active = false;
    };
  }, []);
  if (routes === null) return <LoadError />;
  if (!routes) return <p role="status">{records ? local.title : compare.title}…</p>;
  return records ? <routes.LocalResults /> : <routes.Comparison />;
}
const extraTitles: Record<string, string> = {
  "/intervals": t("音程辨认练习"),
  "/patterns": t("节奏对比练习"),
  "/beat": t("节拍练习"),
  "/distance": t("音高跨度练习"),
  "/notes": t("参考音辨音"),
  "/adaptive": t("自适应音高练习"),
  "/compare": compare.title,
  "/comparisons": local.title,
};

const pages = [
  ["/", House, t("训练概览"), Dashboard],
  ["/direction", Headphones, t("音高辨别"), Direction],
  ["/explorer", Music2, t("音符探索"), Explorer],
  ["/monitor", Mic, modules.monitor, Monitor],
  ["/control", Activity, modules.control, Control],
  ["/matching", Target, modules.matching, Matching],
  ["/history", ChartNoAxesColumn, t("训练记录"), History],
  ["/settings", Cog, t("设置"), Settings],
] as const;
function App() {
  const { pathname } = useLocation();
  const { settings } = useData();
  useEffect(() => stopPlaybackWhenLeaving(document, window, () => audio.stop()), []);
  useEffect(() => audio.checkVolume(settings.volume), [settings.volume]);
  const [open, toggle] = useState(false);
  useEffect(() => {
    const title =
      extraTitles[pathname] ?? pages.find(([path]) => path === pathname)?.[2] ?? t("音高实验室");
    document.title = `${title} · PitchLab`;
    toggle(false);
    window.scrollTo(0, 0);
    return () => audio.stop();
  }, [pathname]);
  return (
    <>
      <header>
        <div className="wrap bar flex items-center justify-between">
          <Link to="/" className="brand flex items-center gap-3">
            <img width="38" height="36" alt="" src="/logo.svg" />
            PitchLab
          </Link>
          <nav aria-label={t("主导航")}>
            {pages.slice(0, -1).map(([path, Icon, name]) => (
              <NavLink key={path} to={path}>
                <Icon />
                {name}
              </NavLink>
            ))}
          </nav>
          <div className="relative flex items-center gap-2">
            <button
              type="button"
              className="icon"
              aria-label={t("音量")}
              aria-expanded={open}
              onClick={() => toggle(!open)}
            >
              <Volume2 />
            </button>
            <NavLink to="/settings" className="icon" aria-label={t("设置")}>
              <Cog />
            </NavLink>
            {open && (
              <div className="panel pop">
                <Volume />
                <button className="text-link" type="button" onClick={() => toggle(false)}>
                  {t("完成")}
                </button>
              </div>
            )}
          </div>
        </div>
      </header>
      <main className="wrap">
        <Routes>
          {pages.map(([path, , , Page]) => (
            <Route key={path} path={path} element={<Page />} />
          ))}
          <Route path="/comparisons" element={<ComparisonPage records />} />
          <Route
            path="/distance"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/distance"]}…</p>}>
                <RelativeDistance />
              </Suspense>
            }
          />
          <Route
            path="/beat"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/beat"]}…</p>}>
                <Beat />
              </Suspense>
            }
          />
          <Route
            path="/intervals"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/intervals"]}…</p>}>
                <Intervals />
              </Suspense>
            }
          />
          <Route
            path="/patterns"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/patterns"]}…</p>}>
                <Patterns />
              </Suspense>
            }
          />
          <Route
            path="/notes"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/notes"]}…</p>}>
                <GuidedNotes />
              </Suspense>
            }
          />
          <Route
            path="/adaptive"
            element={
              <Suspense fallback={<p role="status">{extraTitles["/adaptive"]}…</p>}>
                <Adaptive />
              </Suspense>
            }
          />
          <Route path="/compare" element={<ComparisonPage />} />
          <Route path="*" element={<Navigate replace to="/" />} />
        </Routes>
      </main>
    </>
  );
}
const root = document.getElementById("root");
if (root)
  createRoot(root).render(
    <StrictMode>
      {/* A link and immediate Back must retire pending audio and one-use confirmations. */}
      <BrowserRouter useTransitions={false}>
        <Provider>
          <App />
        </Provider>
      </BrowserRouter>
    </StrictMode>,
  );
