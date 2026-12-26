import { leadMs, prepareLegacy, prepareTones, type Sound, type ToneEvent } from "./toneSchedule";

const reference: Sound = { durationMs: 820, gapMs: 0, attackMs: 12, releaseMs: 35, peakGain: 0.16 };
type Outcome = "ended" | "cancelled" | "error";
type Plan = ReturnType<typeof prepareTones>;
type Voice = { osc: OscillatorNode; gain: GainNode };
const graceMs = 4000;
function watchdog(fail: () => void, ms: number) {
  const timer = setTimeout(fail, ms);
  return () => clearTimeout(timer);
}

function dispose({ osc, gain }: { osc: OscillatorNode; gain?: GainNode }) {
  try {
    osc.stop();
  } catch {
    // An oscillator can fail before start. Still disconnect both nodes.
  }
  try {
    osc.disconnect();
  } catch {
    // One failed disconnect must not strand the rest of the graph.
  }
  try {
    gain?.disconnect();
  } catch {
    // Continue retiring the other voices.
  }
}

function allocateVoice(ctx: AudioContext): Voice {
  const osc = ctx.createOscillator();
  try {
    return { osc, gain: ctx.createGain() };
  } catch (error) {
    dispose({ osc });
    throw error;
  }
}

function configureVoice({ osc, gain }: Voice, tone: ReturnType<Plan["scheduleAt"]>[number]) {
  const { frequencyHz, peak, at, attackEnd, releaseStart, end } = tone;
  osc.type = "sine";
  osc.frequency.setValueAtTime(frequencyHz, at);
  gain.gain.setValueAtTime(0, at);
  gain.gain.linearRampToValueAtTime(peak, attackEnd);
  gain.gain.setValueAtTime(peak, releaseStart);
  gain.gain.linearRampToValueAtTime(0, end);
}

export class Engine {
  private context?: AudioContext;
  private active?: { explicit: boolean; volume: number; cancel: () => void };

  constructor(
    private createContext = () => new AudioContext(),
    private watch = watchdog,
  ) {}

  async unlock() {
    if (!this.context || this.context.state === "closed") this.context = this.createContext();
    const ctx = this.context;
    if (ctx.state !== "running") await ctx.resume();
    if (ctx !== this.context || ctx.state !== "running") throw Error("audio");
    return ctx;
  }

  stop() {
    this.active?.cancel();
  }

  // Keep a block tied to its first playback context even between questions.
  observePlayback(interrupted: () => void) {
    const ctx = this.context;
    const running = () => !!ctx && ctx === this.context && ctx.state === "running";
    const check = () => {
      if (!running()) interrupted();
    };
    ctx?.addEventListener("statechange", check);
    return {
      running,
      sampleRateHz: ctx?.sampleRate,
      dispose: () => ctx?.removeEventListener("statechange", check),
    };
  }

  checkVolume(volume: number) {
    if (this.active && this.active.volume !== volume) this.stop();
  }

  play(frequencies: readonly number[], volume: number, sound = reference) {
    return this.run(false, volume, () => prepareLegacy(frequencies, volume, sound));
  }

  // Explicit schedules never replace another in-flight schedule on a duplicate gesture.
  playSchedule(events: readonly ToneEvent[], volume: number, finishMs?: number): Promise<Outcome> {
    if (this.active?.explicit) return Promise.resolve("cancelled");
    return this.run(true, volume, () => prepareTones(events, volume, finishMs));
  }

  private run(explicit: boolean, volume: number, prepare: () => Plan): Promise<Outcome> {
    this.stop();
    return new Promise((resolve) => {
      const voices: Voice[] = [];
      let context: AudioContext | undefined;
      let disarm: (() => void) | undefined;
      const owner = { explicit, volume, cancel: () => finish("cancelled") };
      this.active = owner;
      const current = () => this.active === owner;
      const finish = (result: Outcome) => {
        if (!current()) return;
        this.active = undefined;
        disarm?.();
        context?.removeEventListener("statechange", check);
        for (const { osc } of voices) osc.onended = null;
        for (const voice of voices) dispose(voice);
        resolve(result);
      };
      const fail = () => finish("error");
      const check = () => {
        if (!current()) return;
        if (globalThis.document?.hidden) owner.cancel();
        else if (context !== this.context || context?.state !== "running") fail();
      };

      const start = async () => {
        if (globalThis.document?.hidden) return owner.cancel();
        const plan = prepare();
        if (!current()) return;
        disarm = this.watch(() => {
          if (!context) fail();
        }, graceMs);
        const ctx = await this.unlock();
        if (!current()) return;
        context = ctx;
        disarm();
        disarm = this.watch(fail, graceMs + leadMs + plan.durationMs);
        ctx.addEventListener("statechange", check);
        check();
        if (!current()) return;
        // A cold oscillator allocation can take longer than the scheduling lead.
        // Preflight the entire plan first, then allocate only disconnected nodes.
        const checkedAt = ctx.currentTime;
        const count = plan.scheduleAt(checkedAt, ctx.sampleRate).length;
        for (let i = 0; i < count; i++) {
          const voice = allocateVoice(ctx);
          if (!current()) return dispose(voice);
          voices.push(voice);
        }
        check();
        if (!current()) return;
        // Anchor automation once. Never shift an armed schedule or retry a late start.
        const now = ctx.currentTime;
        if (now < checkedAt || now - checkedAt >= graceMs / 1000) return fail();
        const tones = plan.scheduleAt(now, ctx.sampleRate);
        for (const [i, tone] of tones.entries()) {
          const voice = voices[i];
          configureVoice(voice, tone);
          if (!current()) return;
          voice.osc.connect(voice.gain);
          if (!current()) return;
          voice.gain.connect(ctx.destination);
          if (!current()) return;
        }
        let remaining = voices.length;
        for (const { osc } of voices) {
          osc.onended = () => {
            if (!current() || !osc.onended) return;
            osc.onended = null;
            check();
            if (--remaining === 0) finish("ended");
          };
        }
        // Never let Web Audio silently clamp an expired start to "now".
        for (const [i, { at, stopAt }] of tones.entries()) {
          check();
          if (!current()) return;
          const clock = ctx.currentTime;
          if (!current()) return;
          if (!(clock >= now && clock < now + leadMs / 1000)) return fail();
          const { osc } = voices[i];
          osc.start(at);
          if (!current()) return;
          // The envelope has already reached zero at the original end.
          osc.stop(stopAt);
        }
      };
      void start().catch(fail);
    });
  }
}
export const audio = new Engine();
