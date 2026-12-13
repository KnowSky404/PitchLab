export const modes = { practice: "练习", assessment: "测评" };
export const statuses = {
  completed: "已完成",
  invalid: "无效",
  incomplete: "未完成",
  abandoned: "已中止",
};
export const reasons = {
  pending: "播放未完成",
  cancelled: "已取消",
  audio: "音频中断",
  abandoned: "已中止",
};
export const answers = { higher: "更高", lower: "更低" };
export const audioError = "无法播放声音，请检查浏览器的音频权限和输出设备，再点击重试。";
export function percent(n: number | null) {
  return n === null ? "—" : `${Math.round(n * 100)}%`;
}
export function duration(ms: number) {
  const seconds = Math.round(ms / 1000);
  return seconds < 60 ? `${seconds} 秒` : `${Math.floor(seconds / 60)} 分 ${seconds % 60} 秒`;
}
export function day(iso: string) {
  const d = new Date(iso);
  return [
    d.getFullYear(),
    String(d.getMonth() + 1).padStart(2, "0"),
    String(d.getDate()).padStart(2, "0"),
  ].join("-");
}
export function timestamp(iso: string) {
  return new Date(iso).toLocaleString("zh-CN", {
    month: "numeric",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    year: "numeric",
  });
}
