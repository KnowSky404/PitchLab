import { Microphone } from "./capture";
import { audio } from "./engine";
import {
  begin,
  measure,
  parseVocal,
  target,
  type Conditions,
  type Config,
  type Vocal,
} from "../domain/vocal/session";
import { point, rules, type Point } from "../domain/vocal/score";
import type { Frame } from "./yin";

export type Phase = "request" | "reference" | "respond" | "idle" | "error";
type Events = {
  phase: (phase: Phase, order: number, hz: number | null) => void;
  live: (frame: Frame, points: Point[]) => void;
  save: (s: Vocal) => void;
  result: (s: Vocal) => void;
};
export class VocalRun {
  private mic = new Microphone(() => this.stop(true));
  private closed = false;
  private session?: Vocal;
  private started = 0;
  private hz: number | null = null;
  private replays = 0;
  private responding = false;
  private guard?: ReturnType<typeof setTimeout>;
  private points: Point[] = [];
  constructor(
    private events: Events,
    private config: Config | null,
    private volume: number,
    private keep: boolean,
  ) {}
  async start(conditions: Conditions) {
    this.events.phase("request", 1, null);
    try {
      const settings = await this.mic.open();
      if (this.closed) return;
      if (this.config) {
        this.session = begin(
          this.config,
          crypto.randomUUID(),
          new Date().toISOString(),
          this.volume,
          conditions,
          settings,
        );
        this.started = performance.now();
        this.events.save(this.session);
      }
      await this.next();
    } catch {
      this.stop(true);
    }
  }
  private async next(repeat = false) {
    const s = this.session;
    this.points = [];
    this.responding = false;
    this.mic.pause();
    const order = (s?.trials.length ?? 0) + 1;
    const respond = () => {
      if (this.closed) return;
      this.responding = true;
      this.events.phase("respond", order, this.hz);
      this.mic.listen(this.receive);
    };
    if (!s?.protocol.reference) {
      respond();
      return;
    }
    if (!repeat)
      this.hz = target(
        s.protocol.config,
        () => crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32,
      );
    this.events.phase("reference", order, this.hz);
    const ref = s.protocol.reference;
    const result = await audio.play([this.hz as number], this.volume, ref);
    if (this.closed) return;
    if (result !== "ended") {
      this.stop(true);
      return;
    }
    this.guard = setTimeout(respond, ref.guardMs);
  }
  replay() {
    if (
      !this.closed &&
      this.responding &&
      this.session?.protocol.replay === "restart-once" &&
      !this.replays
    ) {
      this.replays++;
      void this.next(true);
    }
  }
  private receive = (frame: Frame) => {
    const s = this.session;
    if (s && frame.ms >= rules.responseMs) {
      this.mic.pause();
      const t = measure(
        s.protocol.config,
        s.sessionId + "-" + (s.trials.length + 1),
        this.hz,
        this.points,
        this.keep,
        this.replays,
      );
      s.trials.push(t);
      if (s.trials.length === s.protocol.trialCount) this.finish("completed");
      else {
        // Only the empty session marker is visible to other tabs during assessment.
        void this.next();
      }
      return;
    }
    this.points.push(point(frame));
    if (this.points.length > 150) this.points.shift();
    if (
      (!s || s.protocol.feedback === "guided") &&
      (this.points.length === 1 || Math.floor(frame.ms / 40) % 3 === 0)
    )
      this.events.live(frame, [...this.points]);
  };
  private snapshot(status: Vocal["status"]) {
    const s = this.session;
    if (!s) throw Error("inactive");
    return parseVocal({
      ...s,
      status,
      durationMs: Math.max(s.trials.length * rules.responseMs, performance.now() - this.started),
      endedAt: status === "incomplete" ? null : new Date().toISOString(),
    });
  }
  checkVolume(volume: number) {
    if (volume !== this.volume) this.stop();
  }
  stop(error = false) {
    this.finish(error ? "invalid" : "abandoned");
  }
  private finish(status: "completed" | "invalid" | "abandoned") {
    if (this.closed) return;
    this.closed = true;
    clearTimeout(this.guard);
    this.mic.close();
    audio.stop();
    this.events.phase(status === "invalid" ? "error" : "idle", 0, null);
    if (this.session) {
      const result = this.snapshot(status);
      this.events.save(result);
      if (status === "completed") this.events.result(result);
    }
  }
}
