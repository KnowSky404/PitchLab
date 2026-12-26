import { LocalResults } from "../features/LocalResults";
import { local } from "../i18n/localResults";
import { t } from "../i18n/locale";
import { StrictMode, useEffect, useState } from "react";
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
    document.title = `${pathname === "/comparisons" ? local.title : pathname === "/compare" ? compare.title : (pages.find(([path]) => path === pathname)?.[2] ?? t("音高实验室"))} · PitchLab`;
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
      <BrowserRouter>
        <Provider>
          <App />
        </Provider>
      </BrowserRouter>
    </StrictMode>,
  );
