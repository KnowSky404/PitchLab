import type { Page } from "@playwright/test";
type Capture = {
  tones: number[];
  onsets: number[];
  peaks: number[];
  writes: string[];
  mic: number;
};
export const capture = (page: Page) =>
  page.evaluate(() => (window as unknown as { capture: Capture }).capture);
export async function muteAndObserve(page: Page) {
  await page.addInitScript(() => {
    if (!localStorage.getItem("pitchlab.language")) localStorage.setItem("pitchlab.language", "en");
    const record: Capture = { tones: [], onsets: [], peaks: [], writes: [], mic: 0 };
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
        Object.assign(window, { suspendAudio: () => this.suspend() });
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
        return o;
      }
    };
  });
}
