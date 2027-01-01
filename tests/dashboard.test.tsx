import { round } from "./practice-fixture";
import { expect, mock, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import { MemoryRouter } from "react-router";
import { begin, measure, parseVocal, type Config } from "../src/domain/vocal/session";
import { defaults, type TrainingRecord } from "../src/storage/schema";
import { protocol } from "../src/domain/training/protocol";
import { Training } from "../src/domain/training/session";
import { duration } from "../src/i18n/zh";

const matching: Config = {
  kind: "matching",
  feedback: "guided",
  minHz: 200,
  maxHz: 240,
  targets: [220],
  source: "fixed",
  holdMs: 500,
  tolerance: 50,
};
const conditions = {
  device: "",
  system: "",
  output: "",
  microphone: "",
  volume: "",
  noise: "",
  notes: "",
};
const capture = {
  rateHz: 48000,
  sampleRate: null,
  channelCount: 1,
  autoGainControl: false,
  echoCancellation: false,
  noiseSuppression: null,
};
function vocalAt(order: number, volume = 30) {
  const startedAt = new Date(order * 60000).toISOString();
  const row = begin(matching, `vocal-${order}`, startedAt, volume, conditions, capture);
  const trial = measure(
    matching,
    `vocal-${order}-1`,
    220,
    Array.from({ length: 125 }, (_, i) => [40 * i, 220]),
    false,
  );
  return parseVocal({
    ...row,
    trials: [trial],
    durationMs: 6000,
    endedAt: new Date(order * 60000 + 6000).toISOString(),
    status: "completed",
  });
}

async function dashboard(sessions: TrainingRecord[], target = defaults.target) {
  mock.module("../src/app/data", () => ({
    useData: () => ({ sessions, settings: { ...defaults, target } }),
  }));
  const { Dashboard } = await import("../src/features/Dashboard");
  return renderToStaticMarkup(
    <MemoryRouter>
      <Dashboard
        quickStart={() => {
          throw Error("Rendering must be silent");
        }}
      />
    </MemoryRouter>,
  );
}

test("training time rounds once after summing raw durations, including partial sessions", async () => {
  const partial = new Training(protocol("practice", 100), 30, "partial", () => 0.25, {
    now: () => 0,
    iso: () => new Date(0).toISOString(),
  }).snapshot();
  const total = async (...times: number[]) => {
    const rows = times.map((durationMs, i) => ({
      ...partial,
      sessionId: String(i),
      durationMs,
    }));
    const text = (await dashboard(rows)).replace(/<[^>]+>/g, "");
    expect(rows.map((row) => row.durationMs)).toEqual(times);
    return text;
  };
  expect(await total()).toContain("累计训练时长0 秒");
  expect(await total(19721.5)).toContain(`累计训练时长${duration(19721.5)}`);
  expect(await total(10400, 10400)).toContain("累计训练时长21 秒");
  expect(await total(59499)).toContain("累计训练时长59 秒");
  expect(await total(59500)).toContain("累计训练时长约 1 分钟");
  expect(await total(89999)).toContain("累计训练时长约 1 分钟");
  expect(await total(90000)).toContain("累计训练时长约 2 分钟");
});

test("dashboard finds five complete vocal sessions even behind newer unrelated rounds", async () => {
  const vocals = Array.from({ length: 6 }, (_, i) => vocalAt(6 - i));
  const sessions: TrainingRecord[] = [
    ...Array.from({ length: 5 }, (_, i) =>
      new Training(protocol("practice", 100), 30, `direction-${i}`, () => 0.25, {
        now: () => 0,
        iso: () => new Date(1000000 + i).toISOString(),
      }).snapshot(),
    ),
    ...vocals,
    vocalAt(0, 20),
    vocalAt(-1, 21),
    vocalAt(-2, 22),
  ];
  const markup = await dashboard(sessions);
  expect(markup).toContain("发声表现");
  expect(markup).toContain("n=6");
  expect(markup).toContain("音量 20%");
  expect(markup).toContain("音量 21%");
  expect(markup).not.toContain("音量 22%");
  expect(markup.match(/<th>[^<]* · 1\/1<\/th>/g)).toHaveLength(7); // five from the first group, one each from two others

  const { VocalTrends } = await import("../src/features/Analysis");
  const history = renderToStaticMarkup(<VocalTrends rows={sessions} />);
  expect(history).toContain("音量 22%");
  expect(history.match(/<th>[^<]* · 1\/1<\/th>/g)).toHaveLength(8);
});

test("practice goal uses the exact current percentage and rounds the required count up", async () => {
  const rows = [round(2, 9), round(1, 9)];
  for (const [target, minimum] of [
    [60, 6],
    [80, 8],
    [81, 9],
    [89, 9],
    [90, 9],
    [91, 10],
    [100, 10],
  ]) {
    const view = await dashboard(rows, target);
    expect(view).toContain(`当前目标 ${target}%`);
    expect(view).toContain(`至少答对 ${minimum} 题`);
    expect(view).toContain(`href="/direction?level=${target <= 90 ? 100 : 200}"`);
  }
});

test("advice separates practice from assessment and vocal results, and honors the smallest preset", async () => {
  const other = [vocalAt(6), round(5, 20, 10, 35, "assessment")];
  const current = round(4, 9, 10);
  const older = round(3, 10, 10);
  expect(await dashboard(other)).toContain("可以先听相差一个八度");
  expect(await dashboard([...other, current])).toContain("目前只有一组");
  const smallest = await dashboard([...other, current, older]);
  expect(smallest).toContain("已是最小预设");
  expect(smallest).toContain('href="/direction?level=10"');
  expect(smallest).not.toContain("两组都达标了，可以试试更小");
});
