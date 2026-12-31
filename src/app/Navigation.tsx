import { ArrowLeft, Clock, Headphones, House, Settings } from "lucide-react";
import { useLayoutEffect, useRef } from "react";
import { Link, useLocation, useNavigate, useNavigationType } from "react-router";
import { t, tr } from "../i18n/locale";
import { moduleTitles } from "../features/Train";

const destinations = [
  ["/", House, tr("首页", "Home")],
  ["/train", Headphones, tr("训练", "Train")],
  ["/history", Clock, tr("记录", "Records")],
  ["/settings", Settings, t("设置")],
] as const;

export function Navigation({ path }: { path: string }) {
  const current = path === "/comparisons" ? "/history" : moduleTitles[path] ? "/train" : path;
  return (
    <nav aria-label={t("主导航")}>
      {destinations.map(([href, Icon, label]) => (
        <Link
          key={href}
          to={href}
          aria-label={label}
          aria-current={current === href ? "page" : undefined}
        >
          <Icon aria-hidden="true" />
          <span className="nav-label" aria-hidden="true">
            {label}
          </span>
        </Link>
      ))}
    </nav>
  );
}

// Only remember public entry links and offsets for the current document.
// Never put records, permissions or confirmation state into browser history.
export function usePageReturn() {
  const { key, pathname } = useLocation();
  const action = useNavigationType();
  const returns = useRef(new Map<string, { y: number; href: string; inMain: boolean }>());
  const navigate = useNavigate();
  useLayoutEffect(() => {
    const prior = history.scrollRestoration;
    history.scrollRestoration = "manual";
    return () => {
      history.scrollRestoration = prior;
    };
  }, []);
  useLayoutEffect(() => {
    const saved = action === "POP" ? returns.current.get(key) : undefined;
    window.scrollTo(0, saved?.y ?? 0);
    if (saved) {
      const link = Array.from(
        document.querySelectorAll<HTMLAnchorElement>(saved.inMain ? "main a" : "header a"),
      ).find((el) => el.pathname + el.search === saved.href);
      link?.focus({ preventScroll: true });
      if (saved.inMain) link?.scrollIntoView({ block: "nearest" });
    }
    const remember = (event: MouseEvent) => {
      if (event.button !== 0 || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey)
        return;
      const link =
        event.target instanceof Element ? event.target.closest<HTMLAnchorElement>("a[href]") : null;
      if (!link || link.origin !== location.origin || link.hasAttribute("download")) return;
      const entries = returns.current;
      if (entries.size >= 64) entries.delete(entries.keys().next().value ?? "");
      entries.set(key, {
        y: window.scrollY,
        href: link.pathname + link.search,
        inMain: !!link.closest("main"),
      });
    };
    document.addEventListener("click", remember, true);
    return () => document.removeEventListener("click", remember, true);
  }, [action, key]);
  const path = pathname.toLowerCase().replace(/\/+$/, "") || "/";
  const fallback = path === "/comparisons" ? "/history" : moduleTitles[path] ? "/train" : null;
  const back = fallback ? (
    <button
      type="button"
      className="icon back"
      aria-label={tr("返回", "Back")}
      onClick={() =>
        history.state?.idx > 0 ? navigate(-1) : navigate(fallback, { replace: true })
      }
    >
      <ArrowLeft aria-hidden="true" />
    </button>
  ) : null;
  return { path, back };
}
