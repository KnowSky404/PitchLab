import { AudioLines, ChevronRight, Drum, Ear, Piano } from "lucide-react";
import { Link } from "react-router";
import { t, tr } from "../i18n/locale";
import { modules } from "../i18n/vocal";
import { compare } from "../i18n/comparison";

const groups = [
  {
    name: tr("听辨", "Listening"),
    icon: Ear,
    items: [
      [
        "/direction",
        t("音高辨别"),
        tr("判断第二个音更高还是更低。", "Decide whether the second tone is higher or lower."),
      ],
      [
        "/adaptive",
        t("自适应音高练习"),
        tr("根据回答逐步调整音高差。", "Practice with a gap that adjusts to your answers."),
      ],
      [
        "/notes",
        t("参考音辨音"),
        tr("对照参考音，选出听到的音名。", "Use a reference to identify a note."),
      ],
      [
        "/distance",
        t("音高跨度练习"),
        tr("比较两组音的跨度。", "Compare the distance between two pairs of tones."),
      ],
      [
        "/intervals",
        t("音程辨认练习"),
        tr("辨认两个上行音之间的音程。", "Name the interval in a rising pair."),
      ],
      [
        "/compare",
        compare.title,
        tr("分别听辨音高与数字振幅的变化。", "Listen for changes in pitch or digital amplitude."),
      ],
    ],
  },
  {
    name: tr("发声", "Voice"),
    icon: AudioLines,
    items: [
      [
        "/control",
        modules.control,
        tr("轻声哼唱，练习滑音或保持。", "Hum a glide or hold a steady tone."),
      ],
      [
        "/matching",
        modules.matching,
        tr("听参考音，再用舒适的音量跟唱。", "Hear a note and match it at a comfortable volume."),
      ],
    ],
  },
  {
    name: tr("节奏", "Rhythm"),
    icon: Drum,
    items: [
      [
        "/beat",
        t("节拍练习"),
        tr("判断偏离拍点的声音是早还是晚。", "Decide whether a beat came early or late."),
      ],
      [
        "/patterns",
        t("节奏对比练习"),
        tr("听两段节奏，判断是否相同。", "Decide whether two rhythms match."),
      ],
    ],
  },
  {
    name: tr("工具", "Tools"),
    icon: Piano,
    items: [
      [
        "/explorer",
        t("音符探索"),
        tr("自由弹奏，查看音名和频率。", "Play notes and explore their frequencies."),
      ],
      [
        "/monitor",
        modules.monitor,
        tr("主动开启麦克风，查看实时音高。", "Start the microphone to see your pitch live."),
      ],
    ],
  },
] as const;

export const trainTitle = tr("训练目录", "Training catalog");
export const moduleTitles: Record<string, string> = Object.fromEntries(
  groups.flatMap(({ items }) => items.map(([path, title]) => [path, title])),
);

export function Train() {
  return (
    <div className="stack train">
      <h1>{trainTitle}</h1>
      <div className="catalog">
        {groups.map(({ name, icon: Icon, items }) => (
          <section key={name} className="panel" aria-label={name}>
            <h2 className="group-title">
              <Icon className="group-icon" aria-hidden="true" />
              {name}
              <span className="group-count">{items.length}</span>
            </h2>
            {items.map(([path, title, hint]) => {
              const id = `hint-${path.slice(1)}`;
              return (
                <Link
                  className="entry"
                  onFocus={({ currentTarget }) => {
                    if (currentTarget.matches(":focus-visible"))
                      currentTarget.scrollIntoView({ block: "nearest" });
                  }}
                  to={path}
                  key={path}
                  aria-label={title}
                  aria-describedby={id}
                >
                  <span>
                    <strong>{title}</strong>
                    <small className="hint" id={id}>
                      {hint}
                    </small>
                  </span>
                  <ChevronRight className="chevron" aria-hidden="true" size={18} />
                </Link>
              );
            })}
          </section>
        ))}
      </div>
    </div>
  );
}
