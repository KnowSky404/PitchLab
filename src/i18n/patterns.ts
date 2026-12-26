import { tr } from "./locale";

export const patterns = {
  intro: tr(
    "听两组节奏，每组四下。两组间会多空一拍。判断两组的节奏是否相同。",
    "Listen to two groups of four pulses with an extra beat between groups. Do the rhythms match?",
  ),
  rule: tr(
    "每分钟 90 拍。每组可能均匀，也可能第三下晚半拍，最后两下挨得更近。",
    "At 90 beats per minute, each group is steady or has a third pulse half a beat late, bringing the last two closer together.",
  ),
  block: tr(
    "共 8 题，相同和不同各 4 题。每题可重播两次，作答后立即查看反馈。",
    "Eight questions, four matches and four differences. Replay up to twice per question. Get feedback after each answer.",
  ),
  caveat: tr(
    "随机二选一平均答对一半。只出现一次紧挨的两下，就说明两组不同。记住两种答案各出现了几次也有帮助。",
    "Uniform guesses average 50%. A close pair in just one group means the rhythms differ. Counting previous answers can also help.",
  ),
  question: tr("两组节奏相同吗？", "Do the rhythms match?"),
  same: tr("相同", "Same"),
  different: tr("不同", "Different"),
  first: tr("第一组", "First group"),
  second: tr("第二组", "Second group"),
  steady: tr("均匀，每两下相隔一拍。", "Steady, one beat between pulses."),
  delayed: tr(
    "第三下晚半拍，最后两下只隔半拍。",
    "Third pulse half a beat late, half a beat between the last two.",
  ),
  diagram: tr("圆点表示每一下，竖线表示拍点。", "Dots show pulses. Vertical lines mark beats."),
};
