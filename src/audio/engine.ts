type Sound = {
  durationMs: number;
  gapMs: number;
  attackMs: number;
  releaseMs: number;
  peakGain: number;
};
const reference: Sound = { durationMs: 820, gapMs: 0, attackMs: 12, releaseMs: 35, peakGain: 0.16 };
type Outcome = "ended" | "cancelled" | "error";
class Engine {
  private context?: AudioContext;
  private cancel?: () => void;
  async unlock() {
    if (!this.context || this.context.state === "closed") this.context = new AudioContext();
    const ctx = this.context;
    if (ctx.state !== "running") await ctx.resume();
    if (ctx.state !== "running") throw Error("audio");
    return ctx;
  }
  stop() {
    this.cancel?.();
  }
  play(frequencies: number[], volume: number, sound = reference): Promise<Outcome> {
    this.stop();
    return new Promise((resolve) => {
      const nodes: { osc: OscillatorNode; gain: GainNode }[] = [];
      let done = false;
      const finish = (result: Outcome) => {
        if (done) return;
        done = true;
        this.cancel = undefined;
        clearTimeout(timeout);
        this.context?.removeEventListener("statechange", check);
        for (const { osc, gain } of nodes) {
          osc.onended = null;
          osc.stop();
          osc.disconnect();
          gain.disconnect();
        }
        resolve(result);
      };
      const check = () => {
        if (this.context?.state !== "running") finish("error");
      };
      const timeout = setTimeout(
        () => finish("error"),
        4000 + frequencies.length * (sound.durationMs + sound.gapMs),
      );
      this.cancel = () => finish("cancelled");
      const start = async () => {
        const ctx = await this.unlock();
        if (done) return;
        check();
        if (done) return;
        ctx.addEventListener("statechange", check);
        const startTime = ctx.currentTime + 0.035;
        if (!frequencies.length || volume < 1 || volume > 100 || !Number.isFinite(volume))
          throw new RangeError();
        frequencies.forEach((freq, i) => {
          if (!(freq > 0 && freq < ctx.sampleRate / 2)) throw new RangeError();
          const osc = ctx.createOscillator(),
            gain = ctx.createGain();
          const at = startTime + (i * (sound.durationMs + sound.gapMs)) / 1000;
          const end = at + sound.durationMs / 1000;
          const peak = (sound.peakGain * volume) / 100;
          osc.type = "sine";
          osc.frequency.setValueAtTime(freq, at);
          gain.gain.setValueAtTime(0, at);
          gain.gain.linearRampToValueAtTime(peak, at + sound.attackMs / 1000);
          gain.gain.setValueAtTime(peak, end - sound.releaseMs / 1000);
          gain.gain.linearRampToValueAtTime(0, end);
          osc.connect(gain).connect(ctx.destination);
          if (i === frequencies.length - 1) osc.onended = () => finish("ended");
          osc.start(at);
          nodes.push({ osc, gain });
          osc.stop(end);
        });
      };
      void start().catch(() => finish("error"));
    });
  }
}
export const audio = new Engine();
