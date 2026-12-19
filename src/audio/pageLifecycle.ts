// Backgrounding and navigation are distinct in SPAs, and pagehide also covers
// a browser back/forward cache entry without installing an unload handler.
export function stopPlaybackWhenLeaving(
  visibility: EventTarget & { readonly hidden: boolean },
  page: EventTarget,
  stop: () => void,
) {
  function onVisibilityChange() {
    if (visibility.hidden) stop();
  }
  visibility.addEventListener("visibilitychange", onVisibilityChange);
  page.addEventListener("pagehide", stop);
  return () => {
    visibility.removeEventListener("visibilitychange", onVisibilityChange);
    page.removeEventListener("pagehide", stop);
  };
}
