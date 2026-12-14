import { tr } from "./locale";
export const modules = {
  monitor: tr("音高监测", "Pitch Monitor"),
  control: tr("音高控制", "Pitch Control"),
  matching: tr("单音匹配", "Pitch Matching"),
};
export const movements = {
  up: tr("↗ 升高", "↗ Rise"),
  down: tr("↘ 降低", "↘ Fall"),
  arch: tr("↗↘ 先升后降", "↗↘ Rise then fall"),
  dip: tr("↘↗ 先降后升", "↘↗ Fall then rise"),
  steady: tr("→ 保持平稳", "→ Hold steady"),
};
export const feedback = {
  guided: tr("实时指导", "Guided"),
  delayed: tr("逐题反馈", "Delayed"),
  unassisted: tr("无辅助测评", "Unassisted"),
};
export const outcomes = {
  success: tr("达标", "Met goal"),
  failure: tr("未达标", "Missed goal"),
  unmeasurable: tr("数据不足", "Insufficient data"),
};
export const fields = {
  device: tr("设备类型", "Device category"),
  system: tr("系统与浏览器", "OS and browser"),
  output: tr("耳机或扬声器", "Headphones or speakers"),
  microphone: tr("麦克风类型", "Microphone type"),
  volume: tr("系统音量", "System volume"),
  noise: tr("环境噪声", "Ambient noise"),
  notes: tr("备注", "Notes"),
};
export const sources = {
  fixed: tr("指定音高", "Fixed pitch"),
  anchor: tr("舒适起点", "Comfort anchor"),
  set: tr("自选集合", "Target set"),
  random: tr("区间内随机", "Random in region"),
};
export function num(n: number | null) {
  return n === null ? "—" : (Math.abs(n) < 0.05 ? 0 : n).toFixed(1);
}
export function signed(n: number | null) {
  return (n !== null && n >= 0.05 ? "+" : "") + num(n);
}

import type { Vocal } from "../domain/vocal/session";
import { t } from "./locale";
export function vocalGroupLabel(s: Vocal) {
  const c = s.protocol.config;
  return [
    modules[s.module],
    feedback[c.feedback],
    c.kind === "control"
      ? movements[c.motion]
      : "±" + c.tolerance + " " + t("音分") + " · " + c.holdMs + " ms",
  ].join(" · ");
}
