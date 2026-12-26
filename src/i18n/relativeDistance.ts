import { tr } from "./locale";
export const distance = {
  intro: tr(
    "听两组音，每组两个音。判断哪一组的两个音相距更远。只比较跨度，不用管音是升高还是降低。",
    "Listen to two pairs. Which pair has the wider pitch gap? Compare the distance, whether the notes rise or fall.",
  ),
  small: tr("小跨度 · 300 音分（小三度）", "Smaller gap · 300 cents (minor third)"),
  large: tr("大跨度 · 700 音分（纯五度）", "Larger gap · 700 cents (perfect fifth)"),
  rule: tr(
    "共 8 题，每组各有 4 次跨度更大。每题可重播两次，作答后立即查看答案。",
    "Eight questions. Each pair is wider four times. Replay each question up to twice and get immediate feedback.",
  ),
  cue: tr(
    "均匀随机猜测的正确概率为 50%。这些音分成高低两组。听出第一对音是否跨组就可能答对，所以本练习不能衡量相对音感。",
    "Uniform guesses average 50%. These notes form a low group and a high group. Hearing whether the first pair crosses groups can reveal the answer. This practice cannot establish relative pitch ability.",
  ),
  limits: tr(
    "只练习，不计总分，不保存。切换页面、转到后台或改变音量会中止练习。",
    "Practice only. No total or saved results. Leaving, switching tabs or changing volume ends the block.",
  ),
  safety: tr(
    "音量未经校准。请从低音量开始，如有不适立即停止并休息。",
    "Output is uncalibrated. Start low. Stop and rest if uncomfortable.",
  ),
  question: tr("哪一组的音高跨度更大？", "Which pair has the wider pitch gap?"),
  first: tr("第一组", "First pair"),
  second: tr("第二组", "Second pair"),
  begin: tr("开始并播放", "Start and play"),
  stop: tr("停止练习", "Stop practice"),
  back: tr("返回练习说明", "Back to instructions"),
  finished: tr("练习完成", "Practice complete"),
  error: tr(
    "练习未能完成，请检查音频输出后重试。",
    "Could not finish. Check audio output and try again.",
  ),
  missing: tr("练习已停止。未作答题数", "Practice stopped. Unanswered"),
};
