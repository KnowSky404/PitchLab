import { t, tr } from "./locale";

export const compare = {
  title: tr("音高与振幅", "Pitch and amplitude"),
  open: tr("试试音高与振幅", "Try pitch and amplitude"),
  pitch: tr("变增益音高辨别", "Pitch with varying gain"),
  gain: tr("数字振幅辨别", "Digital amplitude"),
  pitchHint: tr(
    "注意音高的变化。两音的增益可能相同，也可能不同。完整一组中，只按增益顺序固定作答的正确率为 50%。单个音的频率仍可能提供线索。",
    "Listen for a change in pitch. Gain may stay the same or change. A fixed rule using gain order alone gets 50% across a full block. Either tone’s frequency can give extra clues.",
  ),
  gainHint: tr(
    "两音都是 A4（440 Hz）。比较生成信号的峰值振幅（0.08 和 0.16，调节总音量前）。单个音的振幅就可能提示顺序。",
    "Both tones are A4 (440 Hz). Compare their digital peaks, 0.08 and 0.16 before master scaling. A single tone’s level may reveal the order.",
  ),
  notice: tr(
    "先调低音量。如感不适，请停止并休息。数字振幅不能确定实际响度或声压。",
    "Start at low volume. Stop and rest if uncomfortable. Digital amplitude does not establish perceived loudness or sound pressure.",
  ),
  limits: tr(
    "均匀随机猜测的正确率为 50%。结果仅描述本组表现，不能单独测出相对音高能力或听辨阈值。",
    "Uniform guessing gives 50%. This block alone cannot establish relative pitch ability or a hearing threshold.",
  ),
  ephemeral: tr(
    "仅在完成后可选择保存在本机。不自动保存，不同步。",
    "Optional local save after completion. No automatic saving or sync.",
  ),
  practice: tr(
    "12 题，每题作答前最多重播 32 次，作答后立即反馈。",
    "12 pairs. Replay up to 32 times before answering. Get feedback after each answer.",
  ),
  assessment: tr(
    "24 题，每题只听一次，全部答完后显示反馈。",
    "24 pairs. Listen once per pair. Feedback appears only at the end.",
  ),
  begin: tr("开始并播放", "Start and play"),
  examples: tr("试听示例 · 不计分", "Listen to examples · unscored"),
  exampleGain: tr("A4 同音 · 第二个振幅更大", "Same A4 · second peak larger"),
  up: tr("升高", "Rise"),
  stop: tr("停止本组", "Stop block"),
  warning: tr(
    "停止、切换页面或改变音量会中止本组，不计分。",
    "Stopping, leaving the page or changing volume ends the block without a score.",
  ),
  missing: tr("本组已中止，不计分。未作答题数", "Block stopped without a score. Unanswered"),
  failed: tr(
    "无法完成播放。请检查浏览器和音频输出后再试。",
    "Unable to run this example or block. Check your browser and audio output before trying again.",
  ),
  listening: tr("播放中…", "Playing…"),
  question: tr("哪个信号的生成振幅更大？", "Which signal has the larger digital peak?"),
  gainChoices: [tr("第一个", "First"), tr("第二个", "Second")],
  pitchChoices: [t("更高"), t("更低")],
  reset: tr("返回选择", "Back to setup"),
  result: tr("本组结果", "Block results"),
  total: tr("全部", "Overall"),
  wilson: tr(
    "答对数 / 题数 · 正确率 · 95% Wilson 区间。区间假设每题独立且答对概率相同，仅供描述。",
    "Correct / trials · accuracy · 95% Wilson limits. Descriptive only, assuming independent trials with constant accuracy.",
  ),
  equal: tr("增益相同", "Equal gain"),
  rise: tr("增益上升", "Rising gain"),
  fall: tr("增益下降", "Falling gain"),
  unequal: tr("增益不同", "Unequal gain"),
  aligned: tr("音高与增益同向", "Same direction"),
  opposed: tr("音高与增益反向", "Opposite directions"),
  review: tr("逐题回顾", "Review pairs"),
  answer: tr("正确选项", "Correct choice"),
  task: tr("练习项目", "Exercise"),
  delta: tr("音高差", "Pitch difference"),
  mode: tr("训练方式", "Session mode"),
};
