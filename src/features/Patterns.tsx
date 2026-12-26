import * as rules from "../domain/training/patterns";
import { patterns as c } from "../i18n/patterns";
import { t } from "../i18n/locale";
import { RhythmPractice } from "./RhythmPractice";

function Group({ label, pattern }: { label: string; pattern: rules.Pattern }) {
  return (
    <div className="mt-3">
      <p>
        <strong>{label}</strong> · {c[pattern]}
      </p>
      <svg aria-hidden="true" className="my-1 w-full" viewBox="0 0 320 28">
        <path d="M16 14H304" stroke="currentColor" opacity=".3" />
        <path d="M16 2V26 M112 2V26 M208 2V26 M304 2V26" stroke="currentColor" opacity=".6" />
        {[16, 112, 304].map((x) => (
          <circle key={x} cx={x} cy="14" r="5" fill="currentColor" />
        ))}
        <circle cx={pattern === "steady" ? 208 : 256} cy="14" r="7" className="fill-violet-500" />
      </svg>
    </div>
  );
}

export default function Patterns() {
  return (
    <RhythmPractice
      rules={rules}
      title={t("节奏对比练习")}
      choices={["same", "different"]}
      copy={c}
      feedback={(block) => {
        const result = rules.feedback(block);
        return (
          result && {
            correct: result.correct,
            choice: result.choice,
            explanation: (
              <>
                <Group label={c.first} pattern={result.first} />
                <Group label={c.second} pattern={result.second} />
                <small>{c.diagram}</small>
              </>
            ),
          }
        );
      }}
    />
  );
}
