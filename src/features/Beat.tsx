import * as rules from "../domain/training/beat";
import { beat as c } from "../i18n/beat";
import { t } from "../i18n/locale";
import { RhythmPractice } from "./RhythmPractice";

function Explanation({ timing }: { timing: rules.Timing }) {
  return (
    <div>
      <p>{timing === "early" ? c.before : c.after}</p>
      <svg aria-hidden="true" className="my-2 w-full" viewBox="0 0 320 36">
        <path d="M12 18H308" stroke="currentColor" opacity=".3" />
        <path d="M284 1V35" stroke="currentColor" strokeDasharray="4 3" strokeWidth="2" />
        {[12, 80, 148, 216].map((x) => (
          <circle key={x} cx={x} cy="18" r="5" fill="currentColor" />
        ))}
        <circle cx={timing === "early" ? 267 : 301} cy="18" r="7" className="fill-violet-500" />
      </svg>
      <small>{c.diagram}</small>
    </div>
  );
}

export default function Beat() {
  return (
    <RhythmPractice
      rules={rules}
      title={t("节拍练习")}
      choices={["early", "late"]}
      copy={c}
      feedback={(block) => {
        const result = rules.feedback(block);
        return (
          result && {
            correct: result.correct,
            choice: result.timing,
            explanation: <Explanation timing={result.timing} />,
          }
        );
      }}
    />
  );
}
