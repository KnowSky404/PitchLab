import { openTrain } from "./navigation";
import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";

test("a gesture schedules both independent envelopes on a silent native audio clock", async ({
  page,
}) => {
  // B has no exercise UI. Bundle the source for this isolated fixture only.
  const source = execFileSync("bun", ["build", "src/audio/engine.ts", "--target=browser"], {
    encoding: "utf8",
  });
  await page.setContent("<button>Play</button><output></output>");
  await page.evaluate(async (code) => {
    const url = URL.createObjectURL(new Blob([code], { type: "text/javascript" }));
    const { audio }: typeof import("../src/audio/engine") = await import(url);
    URL.revokeObjectURL(url);
    const ramps: number[][] = [];
    const starts: number[] = [];
    const ends: number[] = [];
    let allocations = 0;
    const Base = window.AudioContext;
    window.AudioContext = class extends Base {
      override createGain() {
        allocations++;
        const gain = super.createGain();
        const param = gain.gain;
        param.value = 0;
        const set = param.setValueAtTime.bind(param);
        const ramp = param.linearRampToValueAtTime.bind(param);
        param.setValueAtTime = (_, t) => set(0, t);
        param.linearRampToValueAtTime = (v, t) => {
          ramps.push([v, t]);
          return ramp(0, t);
        };
        return gain;
      }
      override createOscillator() {
        allocations++;
        const osc = super.createOscillator();
        const start = osc.start.bind(osc);
        const stop = osc.stop.bind(osc);
        osc.start = (at = 0) => {
          starts.push(at);
          start(at);
        };
        osc.stop = (at) => {
          if (at !== undefined) ends.push(at);
          stop(at);
        };
        return osc;
      }
    };
    const tone = {
      waveform: "sine" as const,
      onsetMs: 0,
      durationMs: 400,
      attackMs: 12,
      releaseMs: 25,
      frequencyHz: 440,
      peakGain: 0.08,
    };
    const higher = { ...tone, onsetMs: 600, frequencyHz: 880, peakGain: 0.16 };
    const button = document.querySelector("button");
    const output = document.querySelector("output");
    if (!button || !output) throw Error("fixture");
    button.onclick = async () => {
      const invalid = await audio.playSchedule([tone, { ...higher, peakGain: 1 }], 35);
      const result = await audio.playSchedule([tone, higher], 35);
      output.value = JSON.stringify({
        invalid,
        result,
        allocations,
        ramps,
        starts,
        ends,
      });
    };
  }, source);
  await page.getByRole("button").click();
  const output = page.locator("output");
  await expect(output).not.toBeEmpty();
  const data = JSON.parse(await output.innerText());
  expect(data).toMatchObject({ invalid: "error", result: "ended", allocations: 4 });
  expect(data.starts).toHaveLength(2);
  expect(data.ends).toHaveLength(2);
  expect(data.ramps).toHaveLength(4);
  for (const i of [0, 1]) {
    const at = data.starts[0] + 0.6 * i;
    expect(data.starts[i]).toBeCloseTo(at, 10);
    expect(data.ends[i]).toBeCloseTo(at + 0.4, 10);
    expect(data.ramps[2 * i][0]).toBe(((i ? 0.16 : 0.08) * 35) / 100);
    expect(data.ramps[2 * i][1]).toBeCloseTo(at + 0.012, 10);
    expect(data.ramps[2 * i + 1][0]).toBe(0);
    expect(data.ramps[2 * i + 1][1]).toBeCloseTo(at + 0.4, 10);
  }
});

test("volume, page exit and navigation retire a pending Settings unlock", async ({ page }) => {
  await page.addInitScript(() => {
    let release: () => void;
    const calls = { resumes: 0, nodes: 0 };
    Object.assign(window, { calls, resumeTest: () => release() });
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        calls.resumes++;
        return new Promise<void>((resolve) => {
          release = () => {
            Object.defineProperty(this, "state", { value: "running", configurable: true });
            resolve();
          };
        });
      }
      override createOscillator(): OscillatorNode {
        calls.nodes++;
        throw Error("stale allocation");
      }
    };
  });
  const button = page.getByRole("button", { name: "试听 A4" });
  for (const cause of ["volume", "pagehide", "hidden", "navigation"]) {
    await page.goto("/settings");
    await button.click();
    await expect(page.getByRole("button", { name: "停止试听" })).toBeVisible();
    if (cause === "volume") await page.getByRole("slider").press("ArrowRight");
    if (cause === "pagehide")
      await page.evaluate(() => window.dispatchEvent(new Event("pagehide")));
    if (cause === "hidden")
      await page.evaluate(() => {
        Object.defineProperty(document, "hidden", { value: true, configurable: true });
        document.dispatchEvent(new Event("visibilitychange"));
        Object.defineProperty(document, "hidden", { value: false, configurable: true });
        document.dispatchEvent(new Event("visibilitychange"));
      });
    if (cause === "navigation") {
      await openTrain(page);
      await page.locator('main a[href="/explorer"]').click();
      await expect(page.getByRole("heading", { name: "音符探索" })).toBeVisible();
    } else await expect(button).toBeVisible();
    const calls = await page.evaluate(async () => {
      const fixture = window as unknown as {
        resumeTest: () => void;
        calls: { nodes: number; resumes: number };
      };
      fixture.resumeTest();
      await new Promise((resolve) => requestAnimationFrame(resolve));
      return fixture.calls;
    });
    expect(calls).toEqual({ resumes: 1, nodes: 0 });
  }
});
