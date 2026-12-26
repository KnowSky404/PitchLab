import { expect, test } from "bun:test";
import { Engine } from "../src/audio/engine";
import type { ToneEvent } from "../src/audio/toneSchedule";
import { protocol } from "../src/domain/training/protocol";

const first: ToneEvent = {
  waveform: "sine",
  frequencyHz: 440,
  onsetMs: 0,
  durationMs: 400,
  attackMs: 12,
  releaseMs: 25,
  peakGain: 0.08,
};
const second = { ...first, frequencyHz: 880, peakGain: 0.16, onsetMs: 600 };
const pair = [first, second];
const flush = () => new Promise<void>((resolve) => queueMicrotask(resolve));

function harness() {
  const log: [string, number, ...number[]][] = [];
  const oscillators: { onended: (() => void) | null }[] = [];
  const timers: { fire: () => void; ms: number; armed: boolean }[] = [];
  const listeners = new Set<() => void>();
  let contexts = 0;
  let gains = 0;
  function record(stage: string, i: number, ...values: number[]) {
    log.push([stage, i, ...values]);
    ctx.inject(stage, i);
  }
  const ctx = {
    sampleRate: 48000,
    currentTime: 1,
    state: "running",
    destination: {},
    inject: (_stage: string, _i: number) => {},
    resume: async () => {
      ctx.state = "running";
    },
    addEventListener: (_: string, handler: () => void) => listeners.add(handler),
    removeEventListener: (_: string, handler: () => void) => listeners.delete(handler),
    createOscillator() {
      const i = oscillators.length;
      record("osc", i);
      const osc = {
        type: "",
        onended: null as (() => void) | null,
        frequency: { setValueAtTime: (hz: number, t: number) => record("frequency", i, hz, t) },
        connect: () => record("wire", i),
        start: (at: number) => record("start", i, at),
        stop: (end?: number) => {
          if (end !== undefined) return record("end", i, end);
          record("stop", i);
          osc.onended?.();
          if (!log.some(([op, n]) => op === "start" && n === i)) throw Error("unstarted");
        },
        disconnect: () => record("unwire", i),
      };
      oscillators.push(osc);
      return osc;
    },
    createGain() {
      const i = gains;
      record("gain", i);
      gains++;
      return {
        gain: {
          setValueAtTime: (v: number, t: number) => record("set", i, v, t),
          linearRampToValueAtTime: (v: number, t: number) => record("ramp", i, v, t),
        },
        connect: () => record("output", i),
        disconnect: () => record("disconnect", i),
      };
    },
  };
  const engine = new Engine(
    () => {
      contexts++;
      return ctx as unknown as AudioContext;
    },
    (fire, ms) => {
      const timer = { fire, ms, armed: true };
      timers.push(timer);
      return () => {
        timer.armed = false;
      };
    },
  );
  const calls = (op: string) => log.filter(([action]) => action === op);
  function retired() {
    expect(timers.some((t) => t.armed)).toBe(false);
    expect(listeners.size).toBe(0);
    expect(oscillators.every((osc) => osc.onended === null)).toBe(true);
    expect(calls("stop")).toHaveLength(oscillators.length);
    expect(calls("unwire")).toHaveLength(oscillators.length);
    expect(calls("disconnect")).toHaveLength(gains);
  }
  return {
    engine,
    ctx,
    log,
    calls,
    timers,
    listeners,
    oscillators,
    retired,
    contexts: () => contexts,
  };
}

test("invalid tails, collapsed clocks and rounded Nyquist allocate no nodes", async () => {
  const { engine, ctx, log, contexts, retired } = harness();
  expect(await engine.playSchedule([first, { ...second, peakGain: 1 }], 35)).toBe("error");
  expect(await engine.play([440, NaN], 35)).toBe("error");
  expect(contexts()).toBe(0);
  ctx.sampleRate = 1759.99999;
  expect(await engine.playSchedule([first, { ...second, frequencyHz: 879.99999 }], 35)).toBe(
    "error",
  );
  ctx.sampleRate = 48000;
  for (const time of [NaN, Infinity, -1, 2 ** 48, Number.MAX_VALUE]) {
    ctx.currentTime = time;
    expect(await engine.playSchedule(pair, 35)).toBe("error");
  }
  expect(log).toEqual([]);
  retired();
});

test("a pending resume owns a copy, ignores duplicates and requires both distinct ends", async () => {
  const { engine, ctx, log, calls, timers, oscillators, retired } = harness();
  const gate = Promise.withResolvers<void>();
  ctx.state = "suspended";
  ctx.resume = () => gate.promise;
  const input = [{ ...first }, { ...second }];
  const result = engine.playSchedule(input, 35);
  input[0].frequencyHz = 0;
  input.pop();
  expect(await engine.playSchedule(pair, 35)).toBe("cancelled");
  expect(log).toEqual([]);
  ctx.state = "running";
  gate.resolve();
  await flush();
  expect(timers.map((t) => [t.ms, t.armed])).toEqual([
    [4000, false],
    [5035, true],
  ]);
  timers[0].fire();
  expect(calls("frequency")).toEqual([
    ["frequency", 0, 440, 1.035],
    ["frequency", 1, 880, 1.035 + 0.6],
  ]);
  expect(calls("ramp")).toEqual([
    ["ramp", 0, (0.08 * 35) / 100, 1.035 + 0.012],
    ["ramp", 0, 0, 1.035 + 0.4],
    ["ramp", 1, (0.16 * 35) / 100, 1.035 + 0.612],
    ["ramp", 1, 0, 1.035 + 1],
  ]);
  expect(log.slice(-4).map(([op]) => op)).toEqual(["start", "end", "start", "end"]);
  const last = oscillators[1].onended;
  last?.();
  last?.();
  expect(timers[1].armed).toBe(true);
  oscillators[0].onended?.();
  expect(await result).toBe("ended");
  retired();
});

test("legacy Direction keeps exact arithmetic, with wider Explorer references", async () => {
  const { engine, ctx, oscillators, calls, retired, contexts } = harness();
  ctx.currentTime = 0.101;
  const values = [220, 440];
  const result = engine.play(values, 35, protocol("practice", 1200));
  values[1] = 0;
  await flush();
  for (const i of [0, 1]) {
    const at = 0.101 + 0.035 + (i * 600) / 1000;
    const end = at + 0.4;
    expect(calls("frequency")[i]).toEqual(["frequency", i, i ? 440 : 220, at]);
    expect(calls("set")[2 * i + 1]).toEqual(["set", i, (0.16 * 35) / 100, end - 0.025]);
    expect(calls("ramp")[2 * i]).toEqual(["ramp", i, (0.16 * 35) / 100, at + 0.012]);
    expect(calls("end")[i]).toEqual(["end", i, end]);
    oscillators[i].onended?.();
  }
  expect(await result).toBe("ended");
  for (const hz of [65.4, 1975.53]) {
    const next = engine.play([hz], 100);
    await flush();
    expect(calls("end").at(-1)?.[2]).toBe(0.101 + 0.035 + 0.82);
    oscillators.at(-1)?.onended?.();
    expect(await next).toBe("ended");
  }
  expect(contexts()).toBe(1);
  retired();
});

test("one owner across both paths, stale handlers cannot settle or stop a later play", async () => {
  const { engine, ctx, oscillators, timers, listeners, contexts, retired } = harness();
  const scheduled = engine.playSchedule(pair, 35);
  await flush();
  const stale = oscillators[0].onended;
  const [oldCheck] = listeners;
  const legacy = engine.play([440], 35);
  expect(await scheduled).toBe("cancelled");
  const replacement = engine.playSchedule(pair, 35);
  expect(await legacy).toBe("cancelled");
  ctx.state = "interrupted";
  stale?.();
  oldCheck();
  timers[1].fire();
  ctx.state = "running";
  engine.checkVolume(35);
  expect(timers.at(-1)?.armed).toBe(true);
  engine.checkVolume(36);
  expect(await replacement).toBe("cancelled");
  expect(contexts()).toBe(1);
  retired();
});

for (const how of ["stop", "volume", "timeout", "reject"]) {
  test(`${how} during unlock cannot start after a new gesture`, async () => {
    const { engine, ctx, oscillators, timers, calls, retired } = harness();
    const gate = Promise.withResolvers<void>();
    ctx.state = "suspended";
    ctx.resume = () => gate.promise;
    const pending = engine.playSchedule(pair, 35);
    if (how === "stop") engine.stop();
    if (how === "volume") engine.checkVolume(36);
    if (how === "timeout") timers[0].fire();
    if (how === "reject") gate.reject(Error("denied"));
    expect(await pending).toBe(how === "stop" || how === "volume" ? "cancelled" : "error");
    ctx.state = "running";
    const retry = engine.play([440], 35);
    gate.resolve();
    await flush();
    expect(calls("start")).toHaveLength(1);
    oscillators[0].onended?.();
    expect(await retry).toBe("ended");
    retired();
  });
}

test("interruption, closed or suspended context and playback deadline are terminal", async () => {
  for (const reason of ["suspended", "closed", "interrupted", "timeout"]) {
    const { engine, ctx, timers, oscillators, listeners, retired } = harness();
    const result = engine.playSchedule(pair, 35);
    await flush();
    const ended = oscillators[1].onended;
    if (reason === "timeout") timers[1].fire();
    else {
      ctx.state = reason;
      for (const check of listeners) check();
    }
    ended?.();
    expect(await result).toBe("error");
    retired();
  }
});

test("cold allocation precedes the single scheduling origin for both APIs", async () => {
  for (const legacy of [false, true]) {
    const { engine, ctx, calls, oscillators, retired } = harness();
    ctx.inject = (stage, i) => {
      if (stage === "osc" && i === 0) ctx.currentTime += 0.05;
    };
    const result = legacy
      ? engine.play([440, 880], 35, protocol("practice", 1200))
      : engine.playSchedule(pair, 35);
    await flush();
    const origin = 1.05 + 0.035;
    expect(calls("start")).toEqual([
      ["start", 0, origin],
      ["start", 1, origin + 0.6],
    ]);
    expect(calls("frequency")).toEqual([
      ["frequency", 0, 440, origin],
      ["frequency", 1, 880, origin + 0.6],
    ]);
    for (const osc of oscillators) osc.onended?.();
    expect(await result).toBe("ended");
    retired();
  }
});

test("clock regression, stalls and interruption during allocation release the disconnected graph", async () => {
  for (const clock of [0.99, 5, Infinity, NaN, 1]) {
    const { engine, ctx, calls, retired } = harness();
    ctx.inject = (stage, i) => {
      if (stage === "gain" && i === 1) {
        ctx.currentTime = clock;
        if (clock === 1) ctx.state = "interrupted";
      }
    };
    expect(await engine.playSchedule(pair, 35)).toBe("error");
    expect(calls("frequency")).toHaveLength(0);
    expect(calls("start")).toHaveLength(0);
    retired();
  }
});

test("an expired, regressing or invalid clock after setup starts nothing", async () => {
  for (const clock of [1.035, 1.04, 0.9, NaN, Infinity]) {
    const { engine, ctx, calls, retired } = harness();
    ctx.inject = (stage, i) => {
      if (stage === "output" && i === 1) ctx.currentTime = clock;
    };
    expect(await engine.playSchedule(pair, 35)).toBe("error");
    expect(calls("start")).toHaveLength(0);
    retired();
  }
});

test("failure at each setup and scheduling stage unwinds even partial allocations", async () => {
  for (const stage of [
    "osc",
    "gain",
    "frequency",
    "set",
    "ramp",
    "wire",
    "output",
    "start",
    "end",
  ]) {
    const { engine, ctx, calls, retired } = harness();
    ctx.inject = (op, i) => {
      if (op === stage && i === 1) throw Error(stage);
    };
    expect(await engine.playSchedule(pair, 35)).toBe("error");
    expect(calls("start")).toHaveLength(["start", "end"].includes(stage) ? 2 : 0);
    retired();
  }
});

test("cancellation during setup or between starts clears all handlers before stop", async () => {
  for (const stage of ["gain", "frequency", "wire", "output", "start", "end"]) {
    const { engine, ctx, calls, oscillators, retired } = harness();
    const handlers: number[] = [];
    ctx.inject = (op, i) => {
      if (op === stage && i === 0) engine.stop();
      if (op === "stop") handlers.push(oscillators.filter((o) => o.onended).length);
      if (op === "unwire" && i === 0) throw Error("already disconnected");
    };
    expect(await engine.playSchedule(pair, 35)).toBe("cancelled");
    expect(calls("start")).toHaveLength(["start", "end"].includes(stage) ? 1 : 0);
    if (stage === "frequency" || stage === "wire") expect(calls("output")).toHaveLength(0);
    expect(handlers.every((n) => n === 0)).toBe(true);
    retired();
  }
});

const beatMs = (beats: number) => (beats * 60000) / 90;
const finishMs = beatMs(5);
function probe(last: 3.75 | 4.25) {
  return [0, 1, 2, 3, last].map((x) => ({
    ...first,
    onsetMs: beatMs(x),
    durationMs: 60,
    peakGain: 0.12,
  }));
}

test("invalid common deadline or collapsed silent tail fails before node creation", async () => {
  const { engine, ctx, log, contexts, retired } = harness();
  for (const x of [NaN, Infinity, -1, 0, 399, 20001, null as unknown as number]) {
    expect(await engine.playSchedule([first], 35, x)).toBe("error");
  }
  expect(contexts()).toBe(0);
  ctx.currentTime = 2 ** 20;
  expect(await engine.playSchedule([first], 35, 400 + 1e-12)).toBe("error");
  expect(log).toEqual([]);
  retired();
});

test("deadline representability is rechecked at the final anchor", async () => {
  const { engine, ctx, calls, retired } = harness();
  ctx.currentTime = 0;
  ctx.inject = (stage) => {
    if (stage === "gain") ctx.currentTime = 3.9;
  };
  expect(await engine.playSchedule([first], 35, 400 + Number.EPSILON * 512)).toBe("error");
  expect(calls("osc")).toHaveLength(1);
  expect(calls("wire")).toHaveLength(0);
  expect(calls("start")).toHaveLength(0);
  retired();
});

test("explicit exact and maximum deadlines preserve envelope end and stop as planned", async () => {
  for (const ms of [400, 20000]) {
    const { engine, oscillators, calls, retired } = harness();
    const pending = engine.playSchedule([first], 35, ms);
    await flush();
    expect(calls("end")[0][2]).toBeCloseTo(1.035 + ms / 1000, 11);
    expect(calls("ramp").at(-1)?.[3]).toBeCloseTo(1.435, 11);
    oscillators[0].onended?.();
    expect(await pending).toBe("ended");
    retired();
  }
});

for (const last of [3.75, 4.25] as const) {
  test(`probe ${last} keeps five pulse widths and one common stop and watchdog`, async () => {
    for (const rate of [44100, 48000, 96000]) {
      const { engine, ctx, oscillators, calls, timers, retired } = harness();
      ctx.sampleRate = rate;
      const original = probe(last);
      const input = probe(last);
      let settled = false;
      const result = engine.playSchedule(input, 35, finishMs).then((x) => {
        settled = true;
        return x;
      });
      input[4].onsetMs = 0;
      input.pop();
      await flush();
      expect(calls("osc")).toHaveLength(5);
      expect(calls("gain")).toHaveLength(5);
      const origin = 1.035;
      for (let i = 0; i < 5; i++) {
        const start = origin + original[i].onsetMs / 1000;
        expect(calls("start")[i][2]).toBeCloseTo(start, 10);
        expect(calls("frequency")[i][2]).toBe(440);
        const peak = calls("ramp")[2 * i];
        expect(peak[2]).toBeCloseTo(0.042, 10);
        expect(peak[3]).toBeCloseTo(start + 0.012, 10);
        const zero = calls("ramp")[2 * i + 1];
        expect(zero[2]).toBe(0);
        expect(zero[3]).toBeCloseTo(start + 0.06, 10);
        const after = calls("end")[i][2];
        if (i < 4) expect(after).toBeCloseTo(start + 0.06, 10);
        else {
          expect(after).toBe(origin + finishMs / 1000);
          expect((after - zero[3]) * 1000).toBeCloseTo(last === 3.75 ? 773 + 1 / 3 : 440, 8);
        }
      }
      expect(timers.at(-1)?.ms).toBeCloseTo(4035 + finishMs, 9);
      for (const i of [2, 1, 3, 0]) oscillators[i].onended?.();
      ctx.currentTime = origin + 3;
      expect(await engine.playSchedule([first], 35)).toBe("cancelled");
      expect(settled).toBe(false);
      expect(timers.at(-1)?.armed).toBe(true);
      ctx.currentTime = origin + finishMs / 1000;
      oscillators[4].onended?.();
      expect(await result).toBe("ended");
      retired();
    }
  });

  test(`probe ${last} retires cancellation, volume, suspension and watchdog during the silent tail`, async () => {
    for (const cause of ["cancel", "volume", "suspend", "timeout"]) {
      const { engine, ctx, oscillators, timers, retired, listeners } = harness();
      const pending = engine.playSchedule(probe(last), 35, finishMs);
      await flush();
      const stale = oscillators[4].onended;
      const watchdog = timers.at(-1);
      if (!stale || !watchdog?.armed) throw Error("Missing scheduled completion or watchdog");
      for (let i = 0; i < 4; i++) oscillators[i].onended?.();
      ctx.currentTime = 4.035;
      if (cause === "cancel") engine.stop();
      if (cause === "volume") engine.checkVolume(36);
      if (cause === "suspend") {
        ctx.state = "suspended";
        for (const changed of listeners) changed();
      }
      if (cause === "timeout") watchdog.fire();
      expect(await pending).toBe(cause === "cancel" || cause === "volume" ? "cancelled" : "error");
      retired();
      ctx.state = "running";
      const next = engine.playSchedule([first], 35);
      await flush();
      stale();
      expect(timers.at(-1)?.armed).toBe(true);
      oscillators[5].onended?.();
      expect(await next).toBe("ended");
      retired();
    }
  });
}
