import { useEffect, useRef, useState } from "react";

import { Mic, Square } from "lucide-react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { VocalRun, type Phase } from "../audio/vocalRun";
import type { Frame } from "../audio/yin";
import { motions, rules, type Motion, type Point } from "../domain/vocal/score";
import {
  policies,
  protocol,
  type Vocal,
  type Config,
  type Conditions,
} from "../domain/vocal/session";
import { note } from "../domain/music";
import { t, tr } from "../i18n/locale";
import { modules, fields, feedback, movements, sources, num } from "../i18n/vocal";
import { Live, Results, vocalTitle } from "./PitchPlot";

const notes = Array.from({ length: 47 }, (_, i) => note(i + 36));
const blank = {
  device: "",
  system: "",
  output: "",
  microphone: "",
  volume: "",
  noise: "",
  notes: "",
};
function loadAnchor() {
  try {
    const a = Number(localStorage.getItem("pitchlab.anchor"));
    return a >= 65 && a <= 1000 ? String(a) : "";
  } catch {
    return "";
  }
}
function comfortable(points: Point[]) {
  const tail = points.slice(-15);
  const voiced = tail.flatMap(([, f]) => f ?? []).sort((a, b) => a - b);
  if (voiced.length < 14 || voiced[voiced.length - 1] / voiced[0] > 2 ** (45 / 1200)) return null;
  return voiced[7] >= 65 && voiced[7] <= 1000 ? voiced[7].toFixed(2) : null;
}
// One focus handoff per mounted heading, never on subsequent frames or saves.
function focusIfVacant(heading: HTMLHeadingElement | null) {
  if (document.hasFocus() && document.activeElement === document.body) heading?.focus();
}
function Lab({ kind }: { kind: keyof typeof modules }) {
  const { settings, save, sessions } = useData();
  const previous = sessions.find((s) => s.module !== "direction" && s.status === "completed");
  const monitor = kind === "monitor",
    matching = kind === "matching";
  const [anchor, setAnchor] = useState(loadAnchor);
  const [motion, setMotion] = useState<Motion>("up");
  const [policy, setPolicy] = useState<(typeof policies)[number]>("guided");
  const holdHint = matching && policy !== "unassisted" ? "matching-hold-goal" : undefined;
  const [source, setSource] = useState<keyof typeof sources>(anchor ? "anchor" : "fixed");
  const [frequency, setFrequency] = useState(monitor ? "" : anchor);
  const [low, setLow] = useState(anchor),
    [high, setHigh] = useState(anchor),
    [set, setList] = useState("");
  const [tolerance, setTolerance] = useState<10 | 25 | 50 | 100>(100);
  const [hold, setHold] = useState<500 | 1000 | 2000>(1000);
  const [meta, setMeta] = useState<Conditions>(blank);
  const [keep, setKeep] = useState(false);
  const [phase, setPhase] = useState<Phase>("idle");
  const [trial, setTrial] = useState(0);
  const [target, setTarget] = useState<number | null>(null);
  const [live, setLive] = useState<{ frame: Frame; points: Point[] }>();
  const [result, setResult] = useState<Vocal>();
  const [replayed, replay] = useState(false);
  const [memoryError, warn] = useState(false);
  const run = useRef<VocalRun | null>(null);
  useEffect(() => {
    const stop = () => run.current?.stop();
    const hide = () => {
      if (document.hidden) stop();
    };
    document.addEventListener("visibilitychange", hide);
    window.addEventListener("pagehide", stop);
    return () => {
      document.removeEventListener("visibilitychange", hide);
      window.removeEventListener("pagehide", stop);
      stop();
    };
  }, []);
  useEffect(() => {
    run.current?.checkVolume(settings.volume);
  }, [settings.volume]);
  const busy = phase !== "idle" && phase !== "error";
  const single = source === "anchor" ? Number(anchor) : Number(frequency);
  const targets =
    source === "random"
      ? []
      : source === "set"
        ? set
            .trim()
            .split(/[,，\s]+/)
            .map(Number)
        : [single];
  const fixed = source === "fixed" || source === "anchor";
  const config: Config = matching
    ? {
        kind: "matching",
        source,
        minHz: fixed ? single : Number(low),
        maxHz: fixed ? single : Number(high),
        targets,
        tolerance,
        holdMs: hold,
        feedback: policy,
      }
    : { kind: "control", motion, feedback: "guided" };
  let valid = true;
  try {
    if (!monitor) protocol(config);
    else valid = !frequency || (+frequency >= 65 && +frequency <= 1000);
  } catch {
    valid = false;
  }
  const reversed =
    config.kind === "matching" &&
    config.minHz <= 1000 &&
    config.maxHz >= 65 &&
    config.minHz > config.maxHz;
  const boundProps = {
    type: "number",
    required: true,
    min: 65,
    max: 1000,
    step: "any",
    "aria-invalid": reversed || undefined,
    "aria-describedby": reversed ? "matching-range-error" : undefined,
  };
  const candidate = comfortable(live?.points ?? []);
  function start() {
    if (document.hidden || run.current || !valid) return;
    window.scrollTo(0, 0);
    setResult(undefined);
    replay(false);
    setLive(undefined);
    const session = new VocalRun(
      {
        phase(p, i, hz) {
          setPhase(p);
          setTrial(i);
          setTarget(hz);
          setLive(undefined);
          if (p === "idle" || p === "error") run.current = null;
        },
        live(frame, points) {
          setLive({ frame, points });
        },
        save,
        result: setResult,
      },
      monitor ? null : config,
      settings.volume,
      keep,
    );
    run.current = session;
    void session.start(meta);
  }
  return (
    <div className="narrow stack voice" data-stage={busy ? "focus" : result ? "result" : "setup"}>
      <h1>{modules[kind]}</h1>
      {phase === "error" && (
        <p role="alert">
          {tr(
            "麦克风或音频不可用。请使用 HTTPS，允许麦克风权限，检查输入设备并重试。",
            "Audio or microphone unavailable. Use HTTPS, allow microphone access, check the input and retry.",
          )}
        </p>
      )}
      {result && (
        <section className="panel stack">
          <h2 tabIndex={-1} ref={focusIfVacant}>
            {t("已完成")} · {vocalTitle(result)}
          </h2>
          <Results s={result} />
          <small aria-live="polite">
            {sessions.some(
              (row) => row.sessionId === result.sessionId && row.status === "completed",
            )
              ? t("训练结果已保存")
              : tr(
                  "尚未在本机记录中确认本组结果。",
                  "This result has not been verified in local history.",
                )}
          </small>
        </section>
      )}
      <section className="panel stack">
        {!busy ? (
          <>
            <p>
              {monitor
                ? tr(
                    "轻松哼一声，保持片刻。重复几次，选一个自然的起点。这不是音域测试。",
                    "Hum gently for a moment. Repeat and save a comfortable starting pitch. This does not measure your range.",
                  )
                : matching
                  ? tr(
                      "只选舒适的音。戴上耳机听完参考音，再轻哼 5 秒。实时指导和逐题反馈各一题，无辅助测评连续三题，最后显示结果。",
                      "Choose comfortable pitches only. Use headphones, listen, then hum for 5 seconds. Guided and delayed sessions have one trial. Unassisted sessions have three with results at the end.",
                    )
                  : tr(
                      "自然起声，在 5 秒内轻轻滑动音高或保持平稳。双向练习在中途转向。无需加大音量。",
                      "Start comfortably. Glide gently or hold steady for 5 seconds. Reverse halfway for two-way glides. Keep the same volume.",
                    )}
            </p>
            <div className="voiceFields">
              {kind === "control" && (
                <label>
                  {tr("练习动作", "Exercise")}
                  <select value={motion} onChange={(e) => setMotion(e.target.value as Motion)}>
                    {motions.map((k) => (
                      <option key={k} value={k}>
                        {movements[k]}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              {matching && (
                <>
                  <label>
                    {tr("反馈方式", "Feedback")}
                    <select
                      value={policy}
                      onChange={(e) => setPolicy(e.target.value as typeof policy)}
                    >
                      {policies.map((k) => (
                        <option key={k} value={k}>
                          {feedback[k]}
                        </option>
                      ))}
                    </select>
                  </label>
                  <label>
                    {tr("目标来源", "Target source")}
                    <select
                      value={source}
                      onChange={(e) => setSource(e.target.value as typeof source)}
                    >
                      {(Object.keys(sources) as (keyof typeof sources)[]).map((k) => (
                        <option key={k} value={k} disabled={k === "anchor" && !anchor}>
                          {sources[k]}
                          {k === "anchor" && anchor ? ` · ${anchor} Hz` : ""}
                        </option>
                      ))}
                    </select>
                  </label>
                  {!fixed && (
                    <>
                      <label>
                        {tr("舒适下限", "Comfortable minimum")} (Hz)
                        <input
                          {...boundProps}
                          value={low}
                          onChange={(e) => setLow(e.target.value)}
                        />
                      </label>
                      <label>
                        {tr("舒适上限", "Comfortable maximum")} (Hz)
                        <input
                          {...boundProps}
                          value={high}
                          onChange={(e) => setHigh(e.target.value)}
                        />
                      </label>
                    </>
                  )}
                  {source === "set" && (
                    <label>
                      {tr("目标集合，逗号分隔", "Targets, comma-separated")} (Hz)
                      <input value={set} onChange={(e) => setList(e.target.value)} />
                    </label>
                  )}
                  <label>
                    {tr("保持时间", "Required hold")}
                    <select
                      aria-describedby={holdHint}
                      value={hold}
                      onChange={(e) => setHold(+e.target.value as typeof hold)}
                    >
                      {[500, 1000, 2000].map((n) => (
                        <option key={n} value={n}>
                          {n} ms
                        </option>
                      ))}
                    </select>
                  </label>
                </>
              )}
              {(monitor || (matching && source === "fixed")) && (
                <>
                  <label>
                    {tr("目标频率", "Target frequency")} (Hz)
                    {monitor && tr(" · 可留空", " · optional")}
                    <input
                      type="number"
                      min={65}
                      max={1000}
                      step="any"
                      value={frequency}
                      onChange={(e) => setFrequency(e.target.value)}
                    />
                  </label>
                  <label>
                    {tr("按音名选择", "Choose a note")}
                    <select value={frequency} onChange={(e) => setFrequency(e.target.value)}>
                      <option value="">{tr("自定义", "Custom")}</option>
                      {notes.map((n) => (
                        <option key={n.midi} value={n.frequency}>
                          {n.name} · {num(n.frequency)} Hz
                        </option>
                      ))}
                    </select>
                  </label>
                </>
              )}
              {kind !== "control" && (
                <label>
                  {tr("允许偏差", "Tolerance")}
                  <select
                    aria-describedby={holdHint}
                    value={tolerance}
                    onChange={(e) => setTolerance(+e.target.value as typeof tolerance)}
                  >
                    {[100, 50, 25, 10].map((n) => (
                      <option key={n} value={n}>
                        ±{n} {t("音分")}
                      </option>
                    ))}
                  </select>
                </label>
              )}
            </div>
            {reversed ? (
              <small id="matching-range-error" role="alert">
                {tr(
                  "舒适下限不能高于舒适上限。",
                  "The minimum frequency must be less than or equal to the maximum.",
                )}
              </small>
            ) : (
              !valid && (
                <small>
                  {tr(
                    "请在 65–1000 Hz 内选择舒适音高，集合最多 32 个音且须在所选区间内。",
                    "Choose a comfortable pitch within 65–1000 Hz. Use up to 32 targets inside your region.",
                  )}
                </small>
              )
            )}
            {holdHint && (
              <p id={holdHint}>
                {tr(
                  `在目标音高 ±${tolerance} 音分内连续保持至少 ${hold / 1000} 秒。这段时间内，最高音与最低音之差不能超过 ${rules.maxSpreadCents} 音分。`,
                  `Stay within ±${tolerance} cents of the target for at least ${hold / 1000} s without a break. During that hold, the highest and lowest pitches must be no more than ${rules.maxSpreadCents} cents apart.`,
                )}
              </p>
            )}
            {!monitor && (
              <>
                <details>
                  <summary>{tr("测试条件（可选）", "Test conditions (optional)")} ＋</summary>
                  <small>
                    {tr(
                      "这些信息会随记录导出和手动同步，请勿填写隐私信息。",
                      "Included in exports and manual sync. Avoid sensitive information.",
                    )}
                  </small>
                  {previous && previous.module !== "direction" && (
                    <Button
                      variant="outline"
                      onClick={() => setMeta({ ...previous.conditions, notes: "" })}
                    >
                      {tr("沿用上次设备和环境", "Reuse previous equipment and environment")}
                    </Button>
                  )}
                  <div className="voiceFields">
                    {(Object.keys(fields) as (keyof Conditions)[]).map((k) => (
                      <label key={k}>
                        {fields[k]}
                        <input
                          maxLength={150}
                          value={meta[k]}
                          onChange={(e) => setMeta({ ...meta, [k]: e.target.value })}
                        />
                      </label>
                    ))}
                  </div>
                </details>
                <label>
                  <input
                    type="checkbox"
                    checked={keep}
                    onChange={(e) => setKeep(e.target.checked)}
                  />{" "}
                  {tr(
                    "保存每题 5 秒的音高轨迹，随记录导出和同步",
                    "Include 5-second pitch traces in history, exports and sync",
                  )}
                </label>
              </>
            )}
            <small id="capture-policy">
              {monitor
                ? tr(
                    "自由监测，不计分。只有点击保存才会记住舒适起点。",
                    "Free monitoring, no score. Only Save remembers your anchor.",
                  )
                : tr("训练记录自动保存在本机。", "Training records are saved locally.")}
              {matching && (
                <>
                  {" "}
                  {tr("先调低音量。", "Start quietly.")} {t("主音量")} {settings.volume}%
                </>
              )}{" "}
              {tr(
                "声音仅在本机分析，不录音。离开、切至后台或更改音量将停止采集。",
                "Local analysis only. No audio recording. Leaving, backgrounding or changing volume stops capture.",
              )}
            </small>
            <Button disabled={!valid} onClick={start} aria-describedby="capture-policy">
              <Mic />
              {tr("开启麦克风", "Start microphone")}
            </Button>
          </>
        ) : (
          <>
            <div className="line flex-wrap capture-heading">
              <h2 tabIndex={-1} ref={focusIfVacant} role="status">
                {phase === "request"
                  ? tr("等待麦克风权限…", "Waiting for microphone…")
                  : phase === "reference"
                    ? t("正在播放，请仔细听…")
                    : kind === "control"
                      ? movements[motion]
                      : tr("请轻哼", "Hum gently")}
                {matching && trial > 0 ? ` · ${trial}/${policy === "unassisted" ? 3 : 1}` : ""}
              </h2>
              <Button variant="outline" onClick={() => run.current?.stop()}>
                <Square />
                {t("停止")}
              </Button>
            </div>
            <small className="capture-policy">
              {tr(
                "仅在本机分析，停止后释放麦克风。",
                "Local analysis only. Stop to release the microphone.",
              )}
            </small>
            {live && (
              <Live
                {...live}
                target={monitor ? Number(frequency) || null : target}
                tolerance={tolerance}
                control={kind === "control"}
              />
            )}
            {matching && phase === "respond" && policy === "guided" && !replayed && (
              <Button
                variant="outline"
                onClick={() => {
                  replay(true);
                  run.current?.replay();
                }}
              >
                {tr("重播并重新计时", "Replay and restart")}
              </Button>
            )}
            {monitor && (
              <Button
                disabled={!candidate}
                onClick={() => {
                  if (!candidate) return;
                  try {
                    localStorage.setItem("pitchlab.anchor", candidate);
                    setAnchor(candidate);
                  } catch {
                    warn(true);
                  }
                }}
              >
                {tr("保存舒适起点", "Save comfortable anchor")} {candidate && `${candidate} Hz`}
              </Button>
            )}
          </>
        )}
        {monitor && anchor && (
          <small>
            {tr("已保存起点", "Saved anchor")} · {anchor} Hz
            {!busy && (
              <button
                type="button"
                className="text-link"
                onClick={() => {
                  try {
                    localStorage.removeItem("pitchlab.anchor");
                    setAnchor("");
                    setFrequency("");
                  } catch {
                    warn(true);
                  }
                }}
              >
                {tr("删除起点", "Forget anchor")}
              </button>
            )}
          </small>
        )}
        {memoryError && (
          <small role="alert">{tr("本机存储不可用", "Local storage unavailable")}</small>
        )}
        <small>
          {tr(
            "如有不适、疼痛、疲劳或声音嘶哑，请立即停止并休息。",
            "Stop and rest if you feel discomfort, pain, fatigue or hoarseness.",
          )}
        </small>
      </section>
      {!busy && (
        <section className="panel">
          <h2>{tr("轻松调整音高", "Moving your pitch")}</h2>
          <p>
            {tr(
              "基频是声带每秒振动的次数（Hz），决定听到的音高。音名标记附近的标准音，100 音分等于一个半音。偏高时像叹气一样往下滑，偏低时像提问一样轻轻上扬，不要用力。曲线越平，音高越稳。空白处表示没有可靠读数。",
              "Fundamental frequency counts vocal fold cycles per second (Hz). Note names mark reference pitches. 100 cents is one semitone. When sharp, glide down like a sigh. When flat, rise gently like a question. Avoid pushing louder. A flatter line means steadier pitch. Gaps mean no reliable reading.",
            )}
          </p>
        </section>
      )}
    </div>
  );
}
export function Monitor() {
  return <Lab kind="monitor" />;
}
export function Control() {
  return <Lab kind="control" />;
}
export function Matching() {
  return <Lab kind="matching" />;
}
