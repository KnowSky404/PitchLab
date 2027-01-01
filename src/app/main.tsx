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
import { flushSync } from "react-dom";
import { createRoot } from "react-dom/client";
import {
  BrowserRouter,
  Link,
  Navigate,
  Route,
  Routes,
  useLocation,
  useNavigate,
} from "react-router";
import { Volume2 } from "lucide-react";
import { Train, trainTitle, moduleTitles } from "../features/Train";
import { Navigation, usePageReturn } from "./Navigation";
import { Dashboard } from "../features/Dashboard";
import { Direction } from "../features/Direction";
import { Explorer } from "../features/Explorer";
import { History, useHistoryView } from "../features/History";
import { Settings, Volume } from "../features/Settings";
import { Provider, useData } from "./data";
import { audio } from "../audio/engine";
import { stopPlaybackWhenLeaving } from "../audio/pageLifecycle";
import "../styles/app.css";
import { Monitor, Control, Matching } from "../features/Vocal";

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
          <Link to="/">{tr("返回首页", "Back to Home")}</Link>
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
  if (!routes) return <p role="status">{records ? local.title : moduleTitles["/compare"]}…</p>;
  return records ? <routes.LocalResults /> : <routes.Comparison />;
}
const extraTitles: Record<string, string> = {
  ...moduleTitles,
  "/": tr("今日练习", "Today"),
  "/train": trainTitle,
  "/history": t("训练记录"),
  "/settings": t("设置"),
  "/comparisons": local.title,
};
function App() {
  const { path: pathname, back } = usePageReturn();
  const historyView = useHistoryView();
  const navigate = useNavigate();
  const practice = useRef<((keyboard: boolean) => void) | null>(null);
  function quickStart(keyboard: boolean) {
    if (document.hidden || pathname !== "/") return;
    // Keep unlock in this gesture. Mount first so routing retires any sound check.
    // No playback intent survives in history, a URL, or a later effect.
    flushSync(() => navigate("/direction"));
    practice.current?.(keyboard);
  }
  const volumeButton = useRef<HTMLButtonElement>(null);
  const { settings } = useData();
  useEffect(() => stopPlaybackWhenLeaving(document, window, () => audio.stop()), []);
  useEffect(() => audio.checkVolume(settings.volume), [settings.volume]);
  const [open, toggle] = useState(false);
  useEffect(() => {
    if (!open) return;
    const dismiss = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !event.defaultPrevented) {
        toggle(false);
        volumeButton.current?.focus();
      }
    };
    document.addEventListener("keydown", dismiss);
    return () => document.removeEventListener("keydown", dismiss);
  }, [open]);
  useEffect(() => {
    const title = extraTitles[pathname] ?? t("音高实验室");
    document.title = `${title} · PitchLab`;
    toggle(false);
    return () => audio.stop();
  }, [pathname]);
  return (
    <>
      <header>
        <div className="wrap bar flex items-center justify-between">
          <div className="flex items-center gap-2">
            {back}
            <Link to="/" className="focus-home" aria-label={tr("退出到首页", "Exit to Home")}>
              {tr("退出", "Exit")}
            </Link>
            <Link to="/" className="brand flex items-center gap-3" aria-label="PitchLab">
              <img width="36" height="36" alt="" src="/logo.svg" />
              <span>PitchLab</span>
            </Link>
          </div>
          <Navigation path={pathname} />
          <div className="relative flex items-center gap-2">
            <button
              ref={volumeButton}
              type="button"
              className="icon"
              aria-label={t("音量")}
              aria-expanded={open}
              onClick={() => toggle(!open)}
            >
              <Volume2 />
            </button>
            {open && (
              <div className="panel pop">
                <Volume />
                <button
                  className="text-link"
                  type="button"
                  onClick={() => {
                    toggle(false);
                    volumeButton.current?.focus();
                  }}
                >
                  {t("完成")}
                </button>
              </div>
            )}
          </div>
        </div>
      </header>
      <main className="wrap">
        <Routes>
          <Route path="/" element={<Dashboard quickStart={quickStart} />} />
          <Route path="/train" element={<Train />} />
          <Route path="/direction" element={<Direction quickStart={practice} />} />
          <Route path="/explorer" element={<Explorer />} />
          <Route path="/monitor" element={<Monitor />} />
          <Route path="/control" element={<Control />} />
          <Route path="/matching" element={<Matching />} />
          <Route path="/history" element={<History {...historyView} />} />
          <Route path="/settings" element={<Settings />} />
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
