import { expect, test } from "bun:test";
import { stopPlaybackWhenLeaving } from "../src/audio/pageLifecycle";

test("foreground events do not start or stop playback; background and page exit stop it", () => {
  const document = Object.assign(new EventTarget(), { hidden: false });
  const window = new EventTarget();
  let stops = 0;
  const remove = stopPlaybackWhenLeaving(document, window, () => stops++);
  document.dispatchEvent(new Event("visibilitychange"));
  expect(stops).toBe(0);
  document.hidden = true;
  document.dispatchEvent(new Event("visibilitychange"));
  expect(stops).toBe(1);
  document.hidden = false;
  document.dispatchEvent(new Event("visibilitychange"));
  expect(stops).toBe(1);
  window.dispatchEvent(new Event("pagehide"));
  expect(stops).toBe(2);
  remove();
  document.hidden = true;
  document.dispatchEvent(new Event("visibilitychange"));
  window.dispatchEvent(new Event("pagehide"));
  expect(stops).toBe(2);
});
