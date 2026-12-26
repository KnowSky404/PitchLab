import { tr } from "./locale";
export const adaptive = {
  intro: tr(
    "从相差 100 音分的两个音开始。每题只播放一次，判断第二个音更高还是更低。",
    "Start with two tones 100 cents apart. Listen once and decide whether the second tone is higher or lower.",
  ),
  rule: tr(
    "连续答对两次就缩小一档，答错一次就扩大一档。每次尝试调整后重新累计。",
    "Two correct answers in a row narrow the gap by one step. A miss widens it by one. The streak resets after each attempted change.",
  ),
  limits: tr(
    "最多 16 题。累计三次无法继续缩小或扩大时停止，不给建议。中断、切换页面或改变音量会结束本次练习。结果不保存。",
    "Up to 16 pairs. Three attempts to move beyond either end stop practice without a suggestion. Interruptions, leaving or changing volume end the run. Results are never saved.",
  ),
  caveat: tr(
    "均匀随机猜测的正确概率为 50%。单个音的频率也可能提供线索。这是练习，不测量听辨阈值或能力。",
    "Uniform guessing has a 50% chance per pair. A single tone’s frequency can give clues. This practice cannot establish a hearing threshold or ability.",
  ),
  sound: tr(
    "两音的数字增益相同，实际响度与声压未经校准。请从低音量开始，如有不适立即停止并休息。",
    "Both tones have the same digital gain. Loudness and sound pressure are uncalibrated. Start at low volume. Stop and rest if uncomfortable.",
  ),
  start: tr("开始并播放", "Start and play"),
  stop: tr("停止练习", "Stop practice"),
  next: tr("下一题音高差", "Next gap"),
  suggestion: tr("按练习规则，下次可试", "Next gap suggested by the rule"),
  blocked: tr("本次已到边界，音高差不变。", "At the edge. The gap stays the same."),
  limit: tr(
    "三次调整达到边界，本次练习结束。请休息后再试。",
    "Three changes were blocked at the edges. Practice has ended. Take a break before trying again.",
  ),
  finished: tr("本组练习完成", "Practice finished"),
  back: tr("返回练习说明", "Back to instructions"),
  stopped: tr("练习已中止。未生成结果。", "Practice stopped. No result was generated."),
  error: tr(
    "练习无法继续，未生成结果。请检查音频输出后再试。",
    "Practice could not continue. No result was generated. Check your audio output before trying again.",
  ),
  progress: tr("当前题目", "Pair"),
  held: tr("再答对一次就尝试缩小音高差。", "One more correct answer will try a narrower gap."),
  levels: tr("音高差（音分）", "Gaps in cents"),
};
