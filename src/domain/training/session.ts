import {
  direction,
  generate,
  type Answer,
  type Pair,
  type Protocol,
  type Random,
} from "./protocol";
import { version } from "../../../package.json";

export type Trial = Pair & {
  order: number;
  trialId: string;
  response: Answer | null;
  correct: boolean | null;
  responseTimeMs: number | null;
  replayCount: number;
  valid: boolean;
  reason: "pending" | "cancelled" | "abandoned" | "audio" | null;
};
export function summarize(trials: Trial[], count: number) {
  const answered = trials.filter((t) => t.valid && t.response !== null);
  const times = answered.flatMap((t) => t.responseTimeMs ?? []).sort((a, b) => a - b);
  const n = times.length;
  const correct = answered.filter((t) => t.response === direction(t)).length;
  const valid = trials.filter((t) => t.valid).length;
  return {
    valid,
    invalid: trials.length - valid,
    answered: answered.length,
    correct,
    omissions: count - answered.length,
    accuracy: answered.length ? correct / answered.length : null,
    meanMs: n ? times.reduce((a, b) => a + b, 0) / n : null,
    medianMs: n ? (times[Math.floor((n - 1) / 2)] + times[Math.floor(n / 2)]) / 2 : null,
  };
}
export interface Session {
  schemaVersion: 1;
  appVersion: string;
  sessionId: string;
  module: "direction";
  protocol: Protocol;
  volume: number;
  gain: number;
  volumeChange: { to: number; atMs: number } | null;
  startedAt: string;
  endedAt: string | null;
  durationMs: number;
  status: "completed" | "abandoned" | "invalid" | "incomplete";
  trials: Trial[];
  summary: ReturnType<typeof summarize>;
}
export function comparable(a: Session, b: Session) {
  return (
    a.status === "completed" &&
    b.status === "completed" &&
    a.volume === b.volume &&
    a.gain === b.gain &&
    Object.entries(a.protocol).every(([k, v]) => b.protocol[k as keyof Protocol] === v)
  );
}
export interface Clock {
  now: () => number;
  iso: () => string;
}
type Phase = "ready" | "playing" | "waiting" | "feedback" | "finished";
export class Training {
  private phase: Phase = "ready";
  private pairs: Pair[];
  private trials: Trial[] = [];
  private started: number;
  private startedAt: string;
  private answeredFrom = 0;
  private result?: Session;
  private volumeChange: Session["volumeChange"] = null;
  constructor(
    readonly protocol: Protocol,
    readonly volume: number,
    readonly id: string,
    random: Random,
    private clock: Clock,
  ) {
    this.pairs = generate(protocol, random);
    this.started = clock.now();
    this.startedAt = clock.iso();
  }
  get state() {
    return this.phase;
  }
  get current() {
    return this.trials.at(-1);
  }
  get index() {
    return this.trials.length + Number(this.phase === "ready");
  }
  play() {
    if (this.phase === "ready") {
      const order = this.index;
      this.trials.push({
        ...this.pairs[order - 1],
        order,
        trialId: `${this.id}-${order}`,
        response: null,
        correct: null,
        responseTimeMs: null,
        replayCount: 0,
        valid: false,
        reason: "pending",
      });
    } else if (this.phase === "waiting" && this.protocol.replay && this.current) {
      this.current.replayCount++;
      this.current.valid = false;
      this.current.reason = "pending";
    } else return;
    this.phase = "playing";
    return this.current;
  }
  played() {
    if (this.phase !== "playing" || !this.current) return;
    this.current.valid = true;
    this.current.reason = null;
    this.phase = "waiting";
    this.answeredFrom = this.clock.now();
  }
  answer(response: Answer) {
    const t = this.current;
    if (this.phase !== "waiting" || !t) return;
    t.responseTimeMs = this.clock.now() - this.answeredFrom;
    t.response = response;
    t.correct = response === direction(t);
    if (this.index === this.protocol.trialCount) this.finish("completed");
    else this.phase = this.protocol.feedback === "immediate" ? "feedback" : "ready";
  }
  next() {
    if (this.phase === "feedback") this.phase = "ready";
  }
  changeVolume(to: number) {
    if (this.phase === "finished" || this.volume === to) return;
    this.volumeChange = { to, atMs: this.clock.now() - this.started };
    this.stop("abandoned");
  }
  stop(reason: "cancelled" | "abandoned" | "audio") {
    if (this.phase === "finished") return;
    if (this.current && !this.current.response) {
      this.current.valid = false;
      this.current.reason = reason;
    }
    this.finish(reason === "abandoned" ? "abandoned" : "invalid");
  }
  private finish(status: Session["status"]) {
    this.phase = "finished";
    this.result = { ...this.snapshot(), status, endedAt: this.clock.iso() };
  }
  snapshot(): Session {
    if (this.result) return this.result;
    return {
      schemaVersion: 1,
      appVersion: version,
      sessionId: this.id,
      module: "direction",
      protocol: this.protocol,
      volume: this.volume,
      volumeChange: this.volumeChange,
      gain: (this.protocol.peakGain * this.volume) / 100,
      startedAt: this.startedAt,
      endedAt: null,
      durationMs: this.clock.now() - this.started,
      status: "incomplete",
      trials: this.trials.map((t) => ({ ...t })),
      summary: summarize(this.trials, this.protocol.trialCount),
    };
  }
}
