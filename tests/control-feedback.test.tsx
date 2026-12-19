import { expect, spyOn, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import { transpose } from "../src/domain/music";
import type { Motion, Point } from "../src/domain/vocal/score";
import { begin, measure, parseVocal } from "../src/domain/vocal/session";
import { Results } from "../src/features/PitchPlot";
import * as locale from "../src/i18n/locale";

function result(motion: Motion, offset: (i: number) => number | null) {
  const config = { kind: "control", feedback: "guided", motion } as const;
  const start = begin(
    config,
    "glide",
    new Date(0).toISOString(),
    30,
    { device: "", system: "", output: "", microphone: "", volume: "", noise: "", notes: "" },
    {
      rateHz: 48000,
      sampleRate: null,
      channelCount: 1,
      autoGainControl: false,
      echoCancellation: false,
      noiseSuppression: null,
    },
  );
  const points = Array.from({ length: 125 }, (_, i): Point => {
    const cents = offset(i);
    return [i * 40, cents === null ? null : transpose(220, cents)];
  });
  const s = parseVocal({
    ...start,
    status: "completed",
    durationMs: 5000,
    endedAt: new Date(5000).toISOString(),
    trials: [measure(config, "glide-1", null, points, false)],
  });
  return renderToStaticMarkup(<Results s={s} />);
}

test("a level hum can be fully consistent but miss a rise or fall", () => {
  for (const motion of ["up", "down"] as const) {
    const html = result(motion, () => 0);
    expect(html).toContain("未达标");
    expect(html).toContain("一致性 100%");
    expect(html).toContain(motion === "up" ? "至少升高 80 音分" : "至少降低 80 音分");
    expect(html).not.toContain("65%");
  }
});

test("a rise with repeated reversals misses consistency alone", () => {
  const html = result("up", (i) => (Math.floor((i * 40) / 500) % 2) * 120);
  expect(html).toContain("净变化 +120.0");
  expect(html).toContain("一致性 56%");
  expect(html).toContain("65%");
  expect(html).not.toContain("至少升高");
});

test("no rise or fall retry advice for success, missing input or other motions", () => {
  for (const html of [
    result("up", (i) => i),
    result("down", () => null),
    result("arch", () => 0),
    result("steady", (i) => i * 2),
  ])
    expect(html).not.toMatch(/至少升高|至少降低|65%/);
});

for (const motion of ["up", "down"] as const) {
  test(`a steady glide opposite to ${motion} needs direction advice in both languages`, () => {
    const opposite = (i: number) => (motion === "up" ? -2 : 2) * i;
    const html = result(motion, opposite);
    expect(html).toContain(motion === "up" ? "至少升高 80 音分" : "至少降低 80 音分");
    expect(html).toContain("一致性 0%");
    expect(html).toContain("沿练习要求的方向平稳滑音，一致性需达到 65%");
    expect(html).not.toContain("减少反向变化");

    const translation = spyOn(locale, "tr").mockImplementation((_, en) => en);
    try {
      const english = result(motion, opposite);
      expect(english).toContain(motion === "up" ? "80 cents higher" : "80 cents lower");
      expect(english).toContain("Consistency 0%");
      expect(english).toContain("Glide steadily in the requested direction. Aim for at least 65%");
      expect(english).not.toContain("fewer changes of direction");
    } finally {
      translation.mockRestore();
    }
  });
}
