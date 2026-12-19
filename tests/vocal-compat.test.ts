import { expect, test } from "bun:test";
import { begin, measure, parseVocal, protocol, type Config } from "../src/domain/vocal/session";
import { defaults, parseRecord } from "../src/storage/schema";
import { parseBackup, type Backup } from "../src/storage/sync";

const config: Config = {
  kind: "matching",
  feedback: "guided",
  source: "fixed",
  targets: [440],
  minHz: 440,
  maxHz: 440,
  tolerance: 25,
  holdMs: 1000,
};
const start = begin(
  config,
  "boundary",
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
const trace = Array.from({ length: 125 }, (_, i): [number, number] => [
  40 * i,
  i % 2 ? 445.75578578542996 : 434.31853533627884,
]);
// Captured from the original v1 scorer, independent of the current match implementation.
const metrics: ReturnType<typeof measure>["metrics"] = {
  frames: 125,
  validMs: 5000,
  coverage: 1,
  sdCents: 22.49927998847968,
  outcome: "failure",
  initialCents: null,
  finalCents: null,
  initialAbsCents: null,
  finalAbsCents: null,
  maeCents: 22.50000000000004,
  medianAbsCents: 22.49999999999997,
  rmseCents: 22.50000000000005,
  inTuneFraction: 1,
  longestMs: 40,
  entryMs: 0,
  qualifiedMs: null,
  reductionCents: null,
  correction: null,
  corrected: false,
};
const old = { trialId: "boundary-1", targetHz: 440, replays: 0, trace, metrics };
const saved = {
  ...start,
  status: "completed",
  durationMs: 6500,
  endedAt: new Date(6500).toISOString(),
  trials: [old],
};

test("v1 history and backup validation preserve the original boundary miss", () => {
  const record = parseRecord(saved);
  expect(record.trials[0]).toEqual(old);
  expect(record.summary).toMatchObject({ unsuccessful: 1, successful: 0 });
  const backup: Backup = {
    schemaVersion: 2,
    syncVersion: 2,
    settings: defaults,
    sessions: [record],
  };
  expect(parseBackup(JSON.parse(JSON.stringify(backup)))).toEqual(backup);
});

test("current boundary holds validate and unrelated metric or trace edits fail", () => {
  const current = measure(config, old.trialId, 440, trace, true);
  expect(parseVocal({ ...saved, trials: [current] }).summary.successful).toBe(1);
  for (const trial of [
    { ...old, metrics: { ...metrics, longestMs: 80 } },
    { ...old, trace: trace.map(([ms]) => [ms, 440]) },
  ])
    expect(() => parseVocal({ ...saved, trials: [trial] })).toThrow();
});

test("an assessment cannot mix incompatible spread rules across trials", () => {
  const assessment = { ...config, feedback: "unassisted" } as const;
  const trials = [1, 2, 3].map((i) => ({ ...old, trialId: `boundary-${i}` }));
  const session = {
    ...saved,
    protocol: protocol(assessment),
    trials,
    durationMs: 19500,
    endedAt: new Date(19500).toISOString(),
  };
  expect(parseVocal(session).summary.unsuccessful).toBe(3);
  const current = measure(assessment, trials[0].trialId, 440, trace, true);
  expect(() => parseVocal({ ...session, trials: [current, ...trials.slice(1)] })).toThrow();
});
