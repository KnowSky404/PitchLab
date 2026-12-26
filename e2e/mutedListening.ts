import type { Page } from "@playwright/test";
type Capture = {
  tones: number[];
  onsets: number[];
  peaks: number[];
  stops: number[];
  zeros: number[];
  ended: number;
  retired: number;
  writes: string[];
  mic: number;
};
export const capture = (page: Page) =>
  page.evaluate(() => (window as unknown as { capture: Capture }).capture);
export async function muteAndObserve(page: Page) {
  await page.addInitScript(() => {
    if (!localStorage.getItem("pitchlab.language")) localStorage.setItem("pitchlab.language", "en");
    const record: Capture = {
      tones: [],
      onsets: [],
      peaks: [],
      stops: [],
      zeros: [],
      ended: 0,
      retired: 0,
      writes: [],
      mic: 0,
    };
    const retired = new Set<OscillatorNode>();
    Object.assign(window, { capture: record });
    const transaction = IDBDatabase.prototype.transaction;
    IDBDatabase.prototype.transaction = function (...args) {
      if (args[1] === "readwrite") record.writes.push(this.name);
      return transaction.apply(this, args);
    };
    if (navigator.mediaDevices)
      navigator.mediaDevices.getUserMedia = async () => {
        record.mic++;
        throw Error("No microphone");
      };
    window.AudioContext = class extends AudioContext {
      constructor() {
        super();
        Object.assign(window, {
          suspendAudio: () => this.suspend(),
          audioNow: () => this.currentTime,
        });
      }
      override createGain() {
        const g = super.createGain(),
          param = g.gain;
        const set = param.setValueAtTime.bind(param),
          ramp = param.linearRampToValueAtTime.bind(param);
        param.value = 0;
        param.setValueAtTime = (_, t) => set(0, t);
        param.linearRampToValueAtTime = (v, t) => {
          if (v > 0) record.peaks.push(v);
          else if (v === 0) record.zeros.push(t);
          return ramp(0, t);
        };
        return g;
      }
      override createOscillator() {
        const o = super.createOscillator();
        const set = o.frequency.setValueAtTime.bind(o.frequency);
        o.frequency.setValueAtTime = (v, t) => {
          record.tones.push(v);
          record.onsets.push(t);
          return set(v, t);
        };
        const stop = o.stop.bind(o);
        o.stop = (t) => {
          if (t !== undefined) record.stops.push(t);
          stop(t);
        };
        // Preserve any prototype observer, even when the inherited method is read-only.
        const disconnect = o.disconnect;
        Object.defineProperty(o, "disconnect", {
          configurable: true,
          value(...args: unknown[]) {
            retired.add(o);
            record.retired = retired.size;
            return Reflect.apply(disconnect, o, args);
          },
        });
        o.addEventListener("ended", () => {
          record.ended++;
        });
        return o;
      }
    };
  });
}
