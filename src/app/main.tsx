import { LocalResults } from "../features/LocalResults";
import { local } from "../i18n/localResults";
import { t, tr } from "../i18n/locale";
import { StrictMode, lazy, Suspense, useEffect, useState } from "react";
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
import { Comparison } from "../features/Comparison";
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
function LoadError() {
  return (
    <p role="alert">
      {tr("练习加载失败。请刷新页面重试。", "Practice failed to load. Refresh the page to retry.")}
    </p>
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
          <Route path="/comparisons" element={<LocalResults />} />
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
          <Route path="/compare" element={<Comparison />} />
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
