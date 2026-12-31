import { local } from "../i18n/localResults";
import { Sync } from "./Sync";
import { t, tr, locale } from "../i18n/locale";
import { useId, useState } from "react";
import { Volume2, Trash2, Download } from "lucide-react";
import { Button } from "../components/Button";
import { useData } from "../app/data";
import { practiceTargets } from "../domain/training/analytics";
import { difficulty, levels } from "../domain/training/protocol";
import { audio } from "../audio/engine";
import { audioError } from "../i18n/zh";
import { settingsSchema } from "../storage/schema";
export function Volume() {
  const { settings, configure } = useData();
  const hint = useId();
  return (
    <>
      <small id={hint}>
        {tr("调整音量会中止正在进行的训练。", "Changing volume ends the active session.")}
      </small>
      <label className="volume">
        {t("主音量")} {settings.volume}%
        <input
          aria-describedby={hint}
          type="range"
          min={1}
          max={100}
          value={settings.volume}
          onChange={(e) => {
            configure({ volume: e.target.valueAsNumber });
          }}
        />
      </label>
    </>
  );
}
export function Settings() {
  const { settings, configure, remove, download, downloadArchive } = useData();
  const [languageError, setLanguageError] = useState(false);
  const [playing, start] = useState(false),
    [failure, fail] = useState(false);
  async function test() {
    if (playing) {
      audio.stop();
      return;
    }
    start(true);
    fail(false);
    const result = await audio.play([440], settings.volume);
    start(false);
    fail(result === "error");
  }
  return (
    <div className="stack narrow">
      <h1>{t("设置")}</h1>
      <section className="panel">
        <label className="line">
          语言 · Language
          <select
            value={locale}
            onChange={(e) => {
              try {
                localStorage.setItem("pitchlab.language", e.target.value);
                location.reload();
              } catch {
                setLanguageError(true);
              }
            }}
          >
            <option value="zh-CN">简体中文</option>
            <option value="en">English</option>
          </select>
        </label>
        {languageError && <p role="alert">无法保存 · Storage unavailable</p>}
      </section>
      <section className="panel stack">
        <h2>{t("显示与声音")}</h2>
        <label className="line">
          {t("主题")}
          <select
            value={settings.theme}
            onChange={(e) => configure({ theme: settingsSchema.shape.theme.parse(e.target.value) })}
          >
            <option value="system">{t("跟随系统")}</option>
            <option value="light">{t("浅色")}</option>
            <option value="dark">{t("深色")}</option>
          </select>
        </label>
        <label className="line">
          {t("显示固定唱名（Do、Re、Mi）")}
          <input
            type="checkbox"
            checked={settings.solfege}
            onChange={(e) => configure({ solfege: e.target.checked })}
          />
        </label>
        <Volume />
        <div>
          <Button variant="outline" onClick={test}>
            <Volume2 />
            {playing ? t("停止试听") : t("试听 A4")}
          </Button>
        </div>
        {failure && <div role="alert">{audioError}</div>}
        <small>{t("请从低音量开始，感到不适时请停止试听。")}</small>
      </section>
      <section className="panel stack">
        <h2>{t("练习偏好")}</h2>
        <label className="line">
          {t("默认练习难度")}
          <select
            value={settings.difficulty}
            onChange={(e) => configure({ difficulty: difficulty.parse(Number(e.target.value)) })}
          >
            {levels.map((l) => (
              <option key={l} value={l}>
                {l} {t("音分")}
              </option>
            ))}
          </select>
        </label>
        <label className="line">
          {t("练习目标")}
          <select
            value={settings.target}
            onChange={(e) => configure({ target: Number(e.target.value) })}
          >
            {practiceTargets(settings.target).map((n) => (
              <option key={n} value={n}>
                {n}%
              </option>
            ))}
          </select>
        </label>
        <p>
          {t(
            "同条件下最近两组练习都达到目标时，首页会建议尝试更小的音高差。此规则仅供学习参考，不代表听辨阈值，也不会自动调整测评。",
          )}
        </p>
      </section>
      <section className="panel stack">
        <h2>{t("本机数据")}</h2>
        <small>{local.scope}</small>
        <p>
          {t(
            "记录仅保存在当前浏览器中，仅在手动操作时同步。清除浏览器存储可能导致数据丢失，请定期导出备份。",
          )}
        </p>
        <div className="flex flex-wrap gap-3">
          <small>
            {tr(
              "Web JSON 不含跨平台归档。清空记录会同时删除该归档。请分别备份，保管好原件，并在独立环境核对。点击下载不代表备份已验证，损坏的原件可能无法恢复。",
              "Web JSON excludes shared history. Clear removes it too. Back up both files privately and check them in a separate environment. A download click cannot verify a backup. A damaged original may be unrecoverable.",
            )}
          </small>
          <Button variant="outline" onClick={download}>
            <Download />
            {t("导出 JSON")}
          </Button>
          {downloadArchive && (
            <Button variant="outline" onClick={downloadArchive}>
              <Download />
              {tr("下载跨平台原件", "Download original shared archive")}
            </Button>
          )}
          <Button variant="danger" onClick={() => remove()}>
            <Trash2 />
            {t("清空训练记录")}
          </Button>
        </div>
      </section>
      <Sync />
    </div>
  );
}
