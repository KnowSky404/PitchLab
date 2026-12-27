import { ArrowDownRight, ArrowUpRight, Square, Volume2 } from "lucide-react";
import { useState } from "react";
import { audio } from "../audio/engine";
import { Button } from "../components/Button";
import { demo } from "../domain/training/comparison";
import { tr } from "../i18n/locale";
import { audioError } from "../i18n/zh";

const [low, high] = demo(1200);
const samples = [
  {
    label: tr("听上行", "Play rising"),
    icon: ArrowUpRight,
    tones: [low, high],
    end: tr("上行，第二个音更高。", "Rising means the second tone is higher."),
  },
  {
    label: tr("听下行", "Play falling"),
    icon: ArrowDownRight,
    tones: [
      { ...low, frequencyHz: high.frequencyHz },
      { ...high, frequencyHz: low.frequencyHz },
    ],
    end: tr("下行，第二个音更低。", "Falling means the second tone is lower."),
  },
];

export function SoundCheck({ volume }: { volume: number }) {
  const [playing, setPlaying] = useState<(typeof samples)[number]>();
  const [message, setMessage] = useState("");

  async function listen(sample: (typeof samples)[number]) {
    if (playing) {
      audio.stop();
      return;
    }
    setPlaying(sample);
    setMessage("");
    // The app stops the managed schedule on route, visibility and volume changes.
    const result = await audio.playSchedule(sample.tones, volume);
    setPlaying(undefined);
    setMessage(
      result === "ended"
        ? sample.end
        : result === "error"
          ? audioError
          : tr("试听已停止。", "Playback stopped."),
    );
  }

  return (
    <section className="sound-check panel" aria-labelledby="sound-title">
      <h2 id="sound-title" className="flex items-center gap-2">
        <Volume2 />
        {tr("低音量试听", "Sound check")}
      </h2>
      <p id="sound-note">
        {tr(
          "先调低设备音量，如有不适请停止。试听不计分、不保存。",
          "Start at low volume. Stop if uncomfortable. Examples are unscored and never saved.",
        )}
      </p>
      <div>
        {samples.map((sample) => (
          <Button
            key={sample.label}
            variant="outline"
            type="button"
            aria-describedby="sound-note"
            disabled={!!playing && playing !== sample}
            onClick={() => listen(sample)}
          >
            {playing === sample ? (
              <>
                <Square />
                {tr("停止", "Stop")}
              </>
            ) : (
              <>
                <sample.icon />
                {sample.label}
              </>
            )}
          </Button>
        ))}
      </div>
      <small role="status">{message}</small>
    </section>
  );
}
