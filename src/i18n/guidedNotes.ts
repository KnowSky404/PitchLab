import { tr } from "./locale";
export const guided = {
  intro: tr(
    "先听参考音 C4，再听第二个音。根据两音的距离，选出第二个音的音名。",
    "Listen to C4, then a second note. Use the distance from C4 to name the second note.",
  ),
  tuning: tr("第 4 八度 · 十二平均律 · A4 = 440 Hz", "Octave 4 · Equal temperament · A4 = 440 Hz"),
  set: tr("候选音", "Note choices"),
  mode: tr("模式", "Mode"),
  preview: tr("单音试听，不计分", "Preview one note without scoring"),
  practice: tr(
    "每个音出现 4 次。每题可重播两次，作答后立即显示答案。",
    "Each note appears four times. Replay up to twice per question and get immediate feedback.",
  ),
  assessment: tr(
    "每个音出现 8 次。每题只听一次，全部答完后查看结果。",
    "Each note appears eight times. Listen once per question and see feedback only after the full set.",
  ),
  chance: tr("均匀随机猜测的预期正确率", "Expected accuracy for uniform guesses"),
  limits: tr(
    "各音出现次数相同，记住试听内容或数题也可能有帮助。这组结果不能衡量绝对音感或总体能力。",
    "Each note appears equally often. Remembering previews or counting can help. This block cannot establish absolute pitch or general ability.",
  ),
  scope: tr(
    "结果不保存。离开页面、切到后台或改变音量将结束本组。",
    "Results are never saved. Leaving, switching tabs or changing volume ends the block.",
  ),
  safety: tr(
    "音量未经校准。请从低音量开始，如有不适立即停止并休息。",
    "Output is uncalibrated. Start low. Stop and rest if uncomfortable.",
  ),
  begin: tr("开始并播放", "Start and play"),
  pairs: tr("题数", "Questions"),
  reference: tr("参考音 C4", "Reference C4"),
  question: tr("第二个音是哪个音？", "Which note came second?"),
  target: tr("实际音", "Target"),
  choice: tr("你的选择", "You chose"),
  mistakes: tr("误选", "Mistaken choices"),
  stop: tr("停止本组", "Stop block"),
  reset: tr("返回设置", "Back to setup"),
  fail: tr(
    "本次未完成。请检查音频输出或刷新后重试。",
    "Could not finish. Check audio output or refresh and try again.",
  ),
  interrupted: tr("本组已中止，未计分。未作答题数", "Block stopped without a score. Unanswered"),
  report: tr("本组结果", "Block results"),
  review: tr("逐题查看", "Review answers"),
  total: tr("答对题数", "Correct answers"),
};
