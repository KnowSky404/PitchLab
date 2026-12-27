import { ArrowRight, Lightbulb } from "lucide-react";
import { Link } from "react-router";
import type { Recommendation } from "../domain/training/analytics";
import { protocol } from "../domain/training/protocol";
import { t, tr } from "../i18n/locale";

function reason({ evidence, goalMet, advanced }: Recommendation) {
  if (!evidence.length)
    return tr(
      "可以先听相差一个八度的两个音，判断第二个音更高还是更低。",
      "Try two tones an octave apart. Is the second one higher or lower?",
    );
  if (evidence.length === 1)
    return tr(
      "目前只有一组可比练习。想对照两次结果，可以先核对上面的设置。",
      "There’s one matching round so far. Check the settings above if you want to compare rounds.",
    );
  if (!goalMet)
    return tr(
      "最近两组中，至少一组低于当前目标。可以再练一次相同的音高差。",
      "At least one round fell short of your current goal. Try the same interval again.",
    );
  if (advanced)
    return tr(
      "两组都达标了，可以试试更小的音高差。",
      "Both rounds meet your current goal. You can try a smaller interval.",
    );
  return tr(
    "两组都达标了。已是最小预设，可以继续在这里练习。",
    "Both rounds meet your current goal at the smallest preset. You can keep practicing here.",
  );
}

type Props = {
  recommendation: Recommendation;
  target: number;
  historyWarning?: "pending" | "unverified";
};

export function PracticeAdvice({ recommendation, target, historyWarning }: Props) {
  const title = (
    <h2 id="advice-title" className="flex items-center gap-3">
      <Lightbulb />
      {t("今日建议")}
    </h2>
  );
  if (historyWarning)
    return (
      <section className="panel advice" aria-labelledby="advice-title">
        {title}
        <p>
          {historyWarning === "pending"
            ? tr("正在刷新训练记录…", "Refreshing practice records…")
            : tr(
                "记录可能不是最新的。请重新加载页面后再查看建议。",
                "Records may be out of date. Reload the page to see your suggestion.",
              )}
        </p>
      </section>
    );
  const { last, next, evidence } = recommendation;
  const total = (last?.protocol ?? protocol("practice", next)).trialCount;
  const minimum = Math.ceil((target * total) / 100);
  return (
    <section className="panel advice" aria-labelledby="advice-title">
      {title}
      <p>
        <strong>
          {tr(`音高辨别 · 当前目标 ${target}%`, `Pitch Direction · Current goal ${target}%`)}
        </strong>
        <small>
          {tr(
            `每组 ${total} 题，至少答对 ${minimum} 题。`,
            `At least ${minimum} correct out of ${total} per round.`,
          )}
        </small>
      </p>
      {last && (
        <>
          <small>
            {last.protocol.difficulty} {t("音分")} · {tr("应用音量", "App volume")} {last.volume}% ·{" "}
            <span className="inline-block max-w-full">
              {last.protocol.minHz}–{last.protocol.maxHz} Hz
            </span>
          </small>
          <dl className="advice-scores">
            {evidence.map(({ correct, answered }, i) => {
              const label = i === 0 ? tr("最近一组", "Latest") : tr("上一组", "Previous");
              return (
                <div key={label}>
                  <dt>{label}</dt>
                  <dd>
                    <strong>
                      {correct}/{answered}
                    </strong>{" "}
                    {correct >= minimum ? tr("达标", "Goal met") : tr("未达标", "Below goal")}
                  </dd>
                </div>
              );
            })}
          </dl>
          <small>
            {tr(
              "只对照练习设置和应用音量相同的完整记录。设备、环境和重播次数可能不同。",
              "We compare completed rounds with matching exercise settings and app volume. Devices, surroundings and replay counts may differ.",
            )}
          </small>
        </>
      )}
      <p>{reason(recommendation)}</p>
      {last && (
        <small>
          {tr(
            "下方链接只选择音高差，不会恢复以前的音量、自定频率范围或设备。",
            "The link selects only the pitch gap. It won’t restore the previous volume, custom frequency range or device.",
          )}
        </small>
      )}
      <Link className="text-link" to={`/direction?level=${next}`}>
        {tr(`试试 ${next} 音分`, `Try ${next} cents`)} <ArrowRight />
      </Link>
    </section>
  );
}
