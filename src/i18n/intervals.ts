import { tr } from "./locale";

export const intervalText = {
  intro: tr(
    "音程是两个音之间的距离。听两个从低到高的音，判断第二个音升高了多少。",
    "An interval is the distance between two pitches. Listen to a rising pair and identify the size of the jump.",
  ),
  set: tr("选择练习范围", "Choose a set"),
  two: tr("二选一", "Two choices"),
  three: tr("三选一", "Three choices"),
  third: tr("小跨度 · 小三度", "Smaller · Minor third"),
  fourth: tr("中等跨度 · 纯四度", "Middle · Perfect fourth"),
  fifth: tr("大跨度 · 纯五度", "Larger · Perfect fifth"),
  steps: tr("个半音", "semitones"),
  eight: tr(
    "共 8 题，每种音程各 4 题。均匀随机猜测平均答对 50%。",
    "Eight questions, four per interval. Uniform guesses average 50%.",
  ),
  twelve: tr(
    "共 12 题，每种音程各 4 题。均匀随机猜测平均答对 33⅓%。",
    "Twelve questions, four per interval. Uniform guesses average 33⅓%.",
  ),
  replay: tr(
    "每题可重播两次，作答后立即查看反馈。",
    "Replay each pair up to twice. Get feedback after each answer.",
  ),
  cue: tr(
    "起音随机。特别高或低的第二个音可能提示答案，记住每种音程出现的次数也有帮助。本练习不能衡量整体音感。",
    "Starting pitches vary. A very high or low second tone can reveal the answer. Counting previous intervals can also help. This exercise cannot measure overall pitch ability.",
  ),
  tuning: tr("十二平均律 · A4 = 440 Hz", "Equal temperament · A4 = 440 Hz"),
  question: tr("第二个音升高了多少？", "How far did the pitch rise?"),
  picked: tr("你的选择", "Your choice"),
  chart: tr(
    "每格代表一个半音，实心圆点表示两个音。",
    "Each step is a semitone. Filled dots mark the two pitches.",
  ),
};
