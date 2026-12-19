import { cents, nearest } from "../domain/music";
import type { Point } from "../domain/vocal/score";
import type { Frame } from "../audio/yin";
import { tr, t } from "../i18n/locale";
import { num, signed, outcomes, fields } from "../i18n/vocal";
import { percent } from "../i18n/zh";
import type { Vocal } from "../domain/vocal/session";

function Trace({
  points,
  reference,
  tolerance = 0,
}: {
  points: Point[];
  reference: number | null;
  tolerance?: number;
}) {
  const ref = reference ?? points.find((p) => p[1])?.[1];
  const span = Math.max(
    200,
    ...points.map(([, f]) => (f && ref ? Math.ceil(Math.abs(cents(f, ref)) / 100) * 100 : 0)),
  );
  const origin = Math.max(0, (points.at(-1)?.[0] ?? 0) - 5000);
  let path = "";
  for (const [i, [ms, f]] of points.entries()) {
    if (!ref || !f || ms < origin) continue;
    const prev = points[i - 1];
    path +=
      (prev?.[1] && prev[0] >= origin && ms - prev[0] <= 60 ? "L" : "M") +
      (ms - origin) / 10 +
      " " +
      (80 - (75 * cents(f, ref)) / span) +
      "h0.1";
  }
  const dy = (75 * tolerance) / span;
  return (
    <figure className="trace">
      <figcaption className="line">
        <span>
          ±{span} {t("音分")}
        </span>
        <span>{ref ? `${num(ref)} Hz` : "—"} · 5 s</span>
      </figcaption>
      <svg
        className="traceChart"
        viewBox="0 0 500 160"
        role="img"
        aria-label={tr(
          "最近五秒的相对音高，空白表示缺测",
          "Relative pitch over five seconds. Gaps indicate missing data.",
        )}
      >
        <title>{tr("音高轨迹", "Pitch trace")}</title>
        <path
          stroke="var(--rule)"
          d="M100 0v160 M200 0v160 M300 0v160 M400 0v160 M0 42h500 M0 118h500"
        />
        <rect y={80 - dy} width="500" height={2 * dy} fill="var(--good)" opacity=".14" />
        <path d="M0 80h500" stroke="var(--muted)" strokeDasharray="6 6" />
        <path
          d={path}
          fill="none"
          stroke="var(--purple)"
          strokeWidth="3"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      </svg>
    </figure>
  );
}
export function Live({
  frame,
  points,
  target,
  tolerance,
  control,
}: {
  frame: Frame;
  points: Point[];
  target: number | null;
  tolerance: number;
  control: boolean;
}) {
  const f = frame.hz,
    n = f ? nearest(f) : null;
  const start = points.find((p) => p[1])?.[1] ?? null;
  const ref = target ?? start;
  const error = f && ref ? cents(f, ref) : null;
  // Match the scorer's allowance for Hz-to-cents roundoff at either limit.
  const limit = tolerance + 1e-8;
  return (
    <div className="stack">
      <div className="line flex-wrap">
        <h2>
          {n ? `${n.name} · ${num(f)} Hz` : tr("等待清晰的声音", "Waiting for a clear voice")}
        </h2>
        <span>
          {tr("置信度", "Confidence")} {percent(frame.confidence)}
        </span>
      </div>
      <div className="summary">
        <span>
          {tr("最近音符偏差", "Nearest note")} {signed(n?.errorCents ?? null)} {t("音分")}
        </span>
        <span>
          {target ? tr("目标", "Target") : tr("起点", "Start")} {num(ref)} Hz · {signed(error)}{" "}
          {t("音分")}
        </span>
        {control && (
          <span>
            {tr("有效帧", "Voiced frames")}{" "}
            {percent(points.filter((p) => p[1]).length / points.length)}
          </span>
        )}
      </div>
      {target && error !== null && (
        <strong>
          {error > limit
            ? tr("↓ 偏高，轻轻降低", "↓ Sharp, ease down")
            : error < -limit
              ? tr("↑ 偏低，轻轻升高", "↑ Flat, ease up")
              : tr("✓ 在目标区间内，保持平稳", "✓ In range, hold steady")}
        </strong>
      )}
      <Trace points={points} reference={ref} tolerance={target ? tolerance : 0} />
    </div>
  );
}
export { vocalGroupLabel as vocalTitle } from "../i18n/vocal";
export function Results({ s }: { s: Vocal }) {
  const { config: c, rules } = s.protocol;
  return (
    <div className="stack vocalResults">
      <small>
        {s.protocol.protocolId} v1 · YIN v1 · {s.capture.rateHz} Hz · {t("音量")} {s.volume}% ·{" "}
        {tr("可测", "Measurable")} {s.summary.measurable}/{s.protocol.trialCount} ·{" "}
        {tr("达标", "Met goal")} {s.summary.successful} · {tr("缺测", "Missing")}{" "}
        {s.summary.missing + s.summary.unmeasurable}
        {c.kind === "matching" && (
          <>
            {" "}
            · {tr("成功纠偏", "Successful corrections")} {s.summary.corrections}
          </>
        )}
      </small>
      {Object.entries(s.conditions)
        .filter(([, v]) => v)
        .map(([k, v]) => (
          <small key={k}>
            {fields[k as keyof typeof fields]} · {v}
          </small>
        ))}
      {s.trials.map(({ trialId, metrics: m, trace, targetHz }, i) => (
        <article key={trialId}>
          <h3>
            {i + 1} · {outcomes[m.outcome]} {targetHz && ` · ${num(targetHz)} Hz`}
          </h3>
          <div className="summary">
            <span>
              {tr("有效覆盖", "Coverage")} {percent(m.coverage)} · {m.frames} {tr("帧", "frames")}
            </span>
            <span>
              {tr("波动标准差", "Pitch SD")} {num(m.sdCents)} {t("音分")}
            </span>
            {"maeCents" in m ? (
              <>
                <span>
                  {tr("初始 → 最终", "Initial → final")} {signed(m.initialCents)} →{" "}
                  {signed(m.finalCents)} {t("音分")}
                </span>
                <span>
                  {tr("平均绝对误差", "Mean absolute error")} {num(m.maeCents)} {t("音分")}
                </span>
                <span>
                  {tr("区间内", "In range")} {percent(m.inTuneFraction)}
                </span>
                <span>
                  {tr("稳定保持", "Stable hold")} {m.longestMs} ms
                </span>
                <span>
                  {tr("达标用时", "Time to hold")} {m.qualifiedMs ?? "—"} ms
                </span>
                <span>
                  {tr("误差减少", "Error reduction")} {signed(m.reductionCents)} {t("音分")}
                </span>
              </>
            ) : (
              <>
                <span>
                  {tr("起点", "Start")} {num(m.startHz)} Hz
                </span>
                <span>
                  {tr("净变化", "Net change")} {signed(m.changeCents)} {t("音分")}
                </span>
                {m.turnCents !== null && (
                  <span>
                    {tr("中点变化", "Midpoint change")} {signed(m.turnCents)} {t("音分")}
                  </span>
                )}
                <span>
                  {tr("一致性", "Consistency")} {percent(m.consistency)}
                </span>
              </>
            )}
          </div>
          {c.kind === "control" &&
            (c.motion === "up" || c.motion === "down") &&
            "directionCorrect" in m &&
            m.outcome === "failure" && (
              <p>
                {m.directionCorrect === false &&
                  (c.motion === "up"
                    ? tr(
                        `试着从舒适的起音轻轻滑高，结束时比起点至少升高 ${rules.changeCents} 音分。`,
                        `Glide gently from a comfortable pitch. Aim to finish at least ${rules.changeCents} cents higher.`,
                      )
                    : tr(
                        `试着从舒适的起音轻轻滑低，结束时比起点至少降低 ${rules.changeCents} 音分。`,
                        `Glide gently from a comfortable pitch. Aim to finish at least ${rules.changeCents} cents lower.`,
                      ))}{" "}
                {m.consistency !== null &&
                  m.consistency < rules.consistency &&
                  tr(
                    `沿练习要求的方向平稳滑音，一致性需达到 ${percent(rules.consistency)}。`,
                    `Glide steadily in the requested direction. Aim for at least ${percent(rules.consistency)} consistency.`,
                  )}
              </p>
            )}
          {m.outcome === "unmeasurable" && (
            <small>
              {tr(
                "请在安静环境中持续轻哼，休息后再试。",
                "Try a sustained gentle hum in a quiet place after resting.",
              )}
            </small>
          )}
          {trace && (
            <Trace
              points={trace}
              reference={targetHz ?? ("startHz" in m ? m.startHz : null)}
              tolerance={c.kind === "matching" ? c.tolerance : 0}
            />
          )}
        </article>
      ))}
    </div>
  );
}
