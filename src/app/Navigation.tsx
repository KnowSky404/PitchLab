import { ArrowLeft, Clock, Headphones, House, Settings } from "lucide-react";
import { useLayoutEffect, useRef } from "react";
import { Link, useLocation, useNavigate, useNavigationType } from "react-router";
import { t, tr } from "../i18n/locale";
import { useData } from "./data";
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
  const returns = useRef(
    new Map<string, { y: number; href: string; source: "main" | "nav" | "header" | "quick" }>(),
  );
  const navigate = useNavigate();
  const { historyWarning } = useData();
  const pending = useRef<{ key: string; restore: () => void } | null>(null);
  const path = pathname.toLowerCase().replace(/\/+$/, "") || "/";
  useLayoutEffect(() => {
    const prior = history.scrollRestoration;
    history.scrollRestoration = "manual";
    return () => {
      history.scrollRestoration = prior;
    };
  }, []);
  useLayoutEffect(() => {
    const saved = action === "POP" ? returns.current.get(key) : undefined;
    const cancel = () => {
      pending.current = null;
    };
    if (!saved) window.scrollTo(0, 0);
    else {
      const restore = () => {
        cancel();
        const link =
          saved.source === "quick"
            ? document.querySelector<HTMLButtonElement>("main [data-quick-start]")
            : Array.from(document.querySelectorAll<HTMLAnchorElement>(`${saved.source} a`)).find(
                (el) => el.pathname + el.search === saved.href && el.getClientRects().length > 0,
              );
        if (!link) return;
        window.scrollTo(0, saved.y);
        link.focus({ preventScroll: true });
        link.scrollIntoView({ block: "nearest" });
      };
      // A returning dashboard or record list rechecks its data before display.
      // Wait for that snapshot, but abandon restoration on new user input.
      // The quick start is static, including when the history read fails.
      if ((path === "/" && saved.source !== "quick") || path === "/history")
        pending.current = { key, restore };
      else restore();
    }
    const interrupts = ["pointerdown", "keydown", "focusin", "wheel", "touchstart"];
    for (const type of interrupts) document.addEventListener(type, cancel, true);
    const remember = (event: MouseEvent) => {
      if (event.button !== 0 || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey)
        return;
      const quick = event.target instanceof Element && event.target.closest("[data-quick-start]");
      const link =
        event.target instanceof Element ? event.target.closest<HTMLAnchorElement>("a[href]") : null;
      if (!quick && (!link || link.origin !== location.origin || link.hasAttribute("download")))
        return;
      const entries = returns.current;
      if (entries.size >= 64) entries.delete(entries.keys().next().value ?? "");
      entries.set(key, {
        y: window.scrollY,
        href: link ? link.pathname + link.search : "",
        source: quick
          ? "quick"
          : link?.closest("main")
            ? "main"
            : link?.closest("nav")
              ? "nav"
              : "header",
      });
    };
    document.addEventListener("click", remember, true);
    return () => {
      cancel();
      for (const type of interrupts) document.removeEventListener(type, cancel, true);
      document.removeEventListener("click", remember, true);
    };
  }, [action, key, path]);
  useLayoutEffect(() => {
    if (historyWarning === "unverified") pending.current = null;
    if (pending.current?.key !== key || historyWarning) return;
    // Allow the provider's layout effect to start the return-time read.
    const frame = requestAnimationFrame(() => pending.current?.restore());
    return () => cancelAnimationFrame(frame);
  }, [key, historyWarning]);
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
