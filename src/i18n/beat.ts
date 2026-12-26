import { tr } from "./locale";

export const rhythm = {
  limits: tr(
    "只练习，不衡量节奏能力，不计总分，不保存。离开页面、切换到后台或调整音量会中止练习。",
    "Practice only. No measure of rhythm skill, total score or saved result. Leaving, switching tabs or changing volume ends practice.",
  ),
  safety: tr(
    "音量未经校准。请从低音量开始，如有不适立即停止并休息。",
    "Output is uncalibrated. Start low. Stop and rest if uncomfortable.",
  ),
  begin: tr("开始并播放", "Start and play"),
  stop: tr("停止练习", "Stop practice"),
  back: tr("返回练习说明", "Back to instructions"),
  finished: tr("练习完成", "Practice complete"),
  error: tr(
    "播放未能完成。请检查音频输出后重试。",
    "Playback did not finish. Check audio output and try again.",
  ),
  missing: tr("练习已停止。未作答题数", "Practice stopped. Unanswered"),
};

export const beat = {
  intro: tr(
    "先听四下均匀的节拍，心里继续数拍。第五下比预期的拍点早，还是晚？",
    "Listen to four steady pulses. Keep counting in your head. Does the fifth pulse come before or after the beat?",
  ),
  rule: tr(
    "每分钟 90 拍。第五下会提前或延后四分之一拍。只需听，不用跟着敲。",
    "At 90 beats per minute, the fifth pulse comes a quarter beat early or late. Just listen. No tapping required.",
  ),
  block: tr(
    "共 8 题，早晚各 4 题。每题可重播两次，作答后立即查看反馈。",
    "Eight questions, four early and four late. Replay each question up to twice. Get feedback after each answer.",
  ),
  caveat: tr(
    "随机二选一平均答对一半。最后两下的间隔和作答前的等待时间都可能提示答案。记住之前“早了”和“晚了”各出现了几次也有帮助。浏览器响应时间会波动。",
    "Uniform guesses average 50%. The last gap and the wait before you can answer can give clues. You can also count how often each answer has come up. Browser timing varies.",
  ),
  question: tr("第五下是早了还是晚了？", "Was the fifth pulse early or late?"),
  early: tr("早了", "Early"),
  late: tr("晚了", "Late"),
  before: tr(
    "第五下提前了四分之一拍，最后两下相隔四分之三拍。",
    "The fifth pulse came a quarter beat early. The last gap was three quarters of a beat.",
  ),
  after: tr(
    "第五下延后了四分之一拍，最后两下相隔一拍又四分之一。",
    "The fifth pulse came a quarter beat late. The last gap was one and a quarter beats.",
  ),
  diagram: tr(
    "圆点表示每一下，虚线是预期的第五拍。",
    "Dots show the pulses. The dashed line marks the expected fifth beat.",
  ),
};
