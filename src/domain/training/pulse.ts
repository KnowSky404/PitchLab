import type { ToneEvent } from "../../audio/toneSchedule";

export const bpm = 90;
export const ms = (beats: number) => (beats * 60_000) / bpm;
export function pulse(onsetMs: number): ToneEvent {
  return Object.freeze({
    waveform: "sine",
    frequencyHz: 440,
    onsetMs,
    durationMs: 60,
    attackMs: 12,
    releaseMs: 25,
    peakGain: 0.12,
  });
}
