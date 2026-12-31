import { Link } from "react-router";
import { compare } from "../i18n/comparison";
import { t } from "../i18n/locale";
import { Minus, Plus, Square } from "lucide-react";
import { useCallback, useRef, useState, type FocusEvent, type KeyboardEvent } from "react";
import { useData } from "../app/data";
import { audio } from "../audio/engine";
import { note } from "../domain/music";
import { Button } from "../components/Button";
import { audioError } from "../i18n/zh";
const shortcuts = "awsedftgyhuj";

// A partly visible button can still be behind the mobile navigation at high zoom.
function revealControl({ currentTarget }: FocusEvent<HTMLButtonElement>) {
  if (currentTarget.matches(":focus-visible")) currentTarget.scrollIntoView({ block: "nearest" });
}

export function Explorer() {
  const { settings } = useData();
  const [octave, setOctave] = useState(4),
    [selected, select] = useState(0);
  const [playing, setPlaying] = useState(false),
    [error, setError] = useState(false);
  const serial = useRef(0);
  const base = 12 * (octave + 1);
  const active = note(base + selected);
  const play = useCallback(
    async (i: number) => {
      if (document.hidden) return;
      select(i);
      const request = ++serial.current;
      setError(false);
      setPlaying(true);
      const result = await audio.play([note(base + i).frequency], settings.volume);
      if (request === serial.current) {
        setPlaying(false);
        setError(result === "error");
      }
    },
    [base, settings.volume],
  );
  function keyDown(e: KeyboardEvent<HTMLButtonElement>) {
    if (
      e.shiftKey ||
      e.ctrlKey ||
      e.altKey ||
      e.metaKey ||
      e.repeat ||
      e.nativeEvent.isComposing ||
      e.defaultPrevented
    )
      return;
    const index = shortcuts.indexOf(e.key.toLowerCase());
    if (index < 0 || e.key.length !== 1) return;
    e.preventDefault();
    void play(index);
  }
  function shift(by: number) {
    audio.stop();
    setOctave((o) => o + by);
  }
  return (
    <div className="stack explorer">
      <h1>{t("音符探索")}</h1>
      <section className="panel stack">
        <div className="line flex-wrap gap-3">
          <div>
            <h2>
              {active.name} {settings.solfege && active.solfege} · {active.frequency.toFixed(2)} Hz
            </h2>
            <p>MIDI {active.midi} · A4 = 440 Hz</p>
          </div>
          <div className="explorer-controls flex items-center gap-3">
            <Button
              variant="ghost"
              disabled={!playing}
              onFocus={revealControl}
              onClick={() => audio.stop()}
            >
              <Square />
              {t("停止")}
            </Button>
            <Button
              aria-label={t("降低八度")}
              variant="outline"
              disabled={octave === 2}
              onFocus={revealControl}
              onClick={() => shift(-1)}
            >
              <Minus />
            </Button>
            <strong>
              C{octave} – B{octave}
            </strong>
            <Button
              aria-label={t("升高八度")}
              variant="outline"
              disabled={octave === 6}
              onFocus={revealControl}
              onClick={() => shift(1)}
            >
              <Plus />
            </Button>
          </div>
        </div>
        {error && <div role="alert">{audioError}</div>}
        <div className="keyboard">
          {Array.from(shortcuts, (key, i) => {
            const n = note(base + i);
            const black = n.name.includes("♯");
            return (
              <button
                type="button"
                key={key}
                className={black ? "black" : "white"}
                aria-pressed={i === selected}
                onKeyDown={keyDown}
                aria-keyshortcuts={key}
                onFocus={revealControl}
                style={
                  black
                    ? { left: `${(([1, 3, 6, 8, 10].indexOf(i) + (i > 4 ? 2 : 1)) * 100) / 7}%` }
                    : undefined
                }
                onClick={() => play(i)}
              >
                {n.name}
                {settings.solfege && <span>{n.solfege}</span>}
                <kbd>{key.toUpperCase()}</kbd>
              </button>
            );
          })}
        </div>
        <p>{t("点按琴键，或聚焦琴键后按对应字母发声。试试 A4，再升高一个八度弹 A5。")}</p>
      </section>
      <section className="panel stack">
        <Button variant="outline" asChild>
          <Link to="/compare">{compare.open}</Link>
        </Button>
        <h2>{t("从声音认识音高")}</h2>
        <div>
          <h3>{t("频率与音量")}</h3>
          <p>
            {t(
              "频率是每秒振动的次数，单位为赫兹（Hz）。频率越高，音越高。音量控制声音的强弱，同一音量下不同的音听起来也可能不一样响。",
            )}
          </p>
        </div>
        <div>
          <h3>{t("八度、半音与音分")}</h3>
          <p>
            {t(
              "十二平均律把一个八度分成 12 个等距的半音。相邻琴键（包括黑键）相差一个半音，也就是 100 音分。升高一个八度，频率翻倍。",
            )}
          </p>
        </div>
        <p>{t("C4 ≈ 261.63 Hz · A4 = 440 Hz · A5 = 880 Hz。这里可以自由试听，无需背出音名。")}</p>
      </section>
    </div>
  );
}
