import { useState } from "react";
import { Volume2, Trash2, Download } from "lucide-react";
import { Button } from "../components/Button";
import { useData } from "../app/data";
import { difficulty, levels } from "../domain/training/protocol";
import { audio } from "../audio/engine";
import { audioError } from "../i18n/zh";
import { settingsSchema } from "../storage/schema";
export function Volume() {
  const { settings, configure } = useData();
  return (
    <label className="volume">
      主音量 {settings.volume}%
      <input
        type="range"
        min={1}
        max={100}
        value={settings.volume}
        onChange={(e) => {
          configure({ volume: e.target.valueAsNumber });
        }}
      />
    </label>
  );
}
export function Settings() {
  const { settings, configure, remove, download } = useData();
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
      <h1>设置</h1>
      <section className="panel stack">
        <h2>显示与声音</h2>
        <label className="line">
          主题
          <select
            value={settings.theme}
            onChange={(e) => configure({ theme: settingsSchema.shape.theme.parse(e.target.value) })}
          >
            <option value="system">跟随系统</option>
            <option value="light">浅色</option>
            <option value="dark">深色</option>
          </select>
        </label>
        <label className="line">
          显示固定唱名（Do、Re、Mi）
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
            {playing ? "停止试听" : "试听 A4"}
          </Button>
        </div>
        {failure && <div role="alert">{audioError}</div>}
        <small>请从低音量开始，感到不适时请停止试听。</small>
      </section>
      <section className="panel stack">
        <h2>练习偏好</h2>
        <label className="line">
          默认练习难度
          <select
            value={settings.difficulty}
            onChange={(e) => configure({ difficulty: difficulty.parse(Number(e.target.value)) })}
          >
            {levels.map((l) => (
              <option key={l} value={l}>
                {l} 音分
              </option>
            ))}
          </select>
        </label>
        <label className="line">
          练习目标
          <select
            value={settings.target}
            onChange={(e) => configure({ target: Number(e.target.value) })}
          >
            {[60, 70, 80, 90, 100].map((n) => (
              <option key={n} value={n}>
                {n}%
              </option>
            ))}
          </select>
        </label>
        <p>
          同条件下最近两组练习都达到目标时，首页会建议尝试更小的音高差。此规则仅供学习参考，不代表听辨阈值，也不会自动调整测评。
        </p>
      </section>
      <section className="panel stack">
        <h2>本机数据</h2>
        <p>
          记录仅保存在当前浏览器中，不会跨设备同步。清除浏览器存储可能导致数据丢失，请定期导出备份。
        </p>
        <div className="flex flex-wrap gap-3">
          <Button variant="outline" onClick={download}>
            <Download />
            导出 JSON
          </Button>
          <Button variant="danger" onClick={() => remove()}>
            <Trash2 />
            清空训练记录
          </Button>
        </div>
      </section>
    </div>
  );
}
