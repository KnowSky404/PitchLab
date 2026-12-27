import { t, locale } from "../i18n/locale";
export const modes = { practice: t("练习"), assessment: t("测评") };
export const statuses = {
  completed: t("已完成"),
  invalid: t("无效"),
  incomplete: t("未完成"),
  abandoned: t("已中止"),
};
export const reasons = {
  pending: t("播放未完成"),
  cancelled: t("已取消"),
  audio: t("音频中断"),
  abandoned: t("已中止"),
};
export const answers = { higher: t("更高"), lower: t("更低") };
export const audioError = t("无法播放声音，请检查浏览器的音频权限和输出设备，再点击重试。");
export function percent(n: number | null) {
  return n === null ? "—" : `${Math.round(n * 100)}%`;
}
export function roundedSeconds(ms: number) {
  return Math.round(ms / 1000);
}
export function duration(ms: number) {
  const seconds = roundedSeconds(ms);
  if (locale === "en")
    return seconds < 60 ? `${seconds} sec` : `${Math.floor(seconds / 60)} min ${seconds % 60} sec`;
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
  return new Date(iso).toLocaleString(locale, {
    month: "numeric",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    year: "numeric",
  });
}
