import { useState, useEffect, useRef } from "react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { tr } from "../i18n/locale";
import {
  MultipleBackups,
  defaultFile,
  endpoint,
  transfer,
  type Destination,
} from "../storage/sync";
function message(e: unknown) {
  const code = e instanceof Error ? e.message : "";
  if (code === "filename")
    return tr("请使用 .json 文件名，不能包含路径。", "Use a .json file name without a path.");
  if (code === "missing")
    return tr(
      "此账号未找到对应的秘密 Gist，请先在源设备上传。",
      "No matching secret Gist. Upload on the source device first.",
    );
  if (code === "incomplete")
    return tr("未能完整查找，请指定 Gist ID。", "Incomplete search. Specify a Gist ID.");
  if (code === "multiple")
    return tr(
      "找到多个同名备份，请选择后重新输入令牌。",
      "Multiple matches. Select a backup and re-enter your token.",
    );
  if (code === "conflict" || code === "HTTP 412")
    return tr(
      "记录冲突或远端已更改，请先备份并检查。",
      "Conflicting records or remote changes. Back up and inspect both copies.",
    );
  if (code === "etag")
    return tr(
      "请让 WebDAV 提供并通过 CORS 暴露强 ETag。",
      "WebDAV must expose a strong ETag via CORS.",
    );
  if (code === "size")
    return tr("超过 950 KB 限制，请使用本地导出。", "Over 950 KB. Use local export.");
  if (code === "destination")
    return tr("请检查地址、编号和凭据。", "Check the address, ID and credentials.");
  if (/^HTTP \d{3}$/.test(code))
    return code + tr("，请检查权限和文件。", " — check access and file.");
  return tr(
    "同步失败，请检查网络、跨域权限、私密性和备份格式。",
    "Sync failed. Check network, CORS, secret Gist visibility and backup format.",
  );
}
export function Sync() {
  const [gist, choose] = useState(true),
    [name, setName] = useState(""),
    [choices, setChoices] = useState<MultipleBackups["choices"]>([]),
    [id, setId] = useState(""),
    [url, setUrl] = useState(""),
    [user, setUser] = useState(""),
    [secret, setSecret] = useState("");
  const [busy, setBusy] = useState(false),
    [status, show] = useState("");
  const pending = useRef<AbortController | null>(null);
  const { snapshot, restore } = useData();
  useEffect(() => () => pending.current?.abort(), []);
  async function run(action: "push" | "pull") {
    if (pending.current) return;
    const controller = new AbortController();
    pending.current = controller;
    const timeout = setTimeout(() => controller.abort(), 45000);
    setBusy(true);
    show("");
    const dest: Destination = gist
      ? { kind: "gist", token: secret, id: id.trim(), name }
      : { kind: "dav", url: url.trim(), user, password: secret };
    try {
      const origin = dest.kind === "gist" ? new URL(endpoint(dest)).origin : endpoint(dest);
      if (
        !window.confirm(
          `${tr("确认向以下站点发送凭据并检查备份？", "Send credentials and check the backup at this site?")}\n${origin}`,
        )
      )
        return;
      const local = await snapshot();
      const push = action === "push";

      const result = await transfer(dest, local, action, controller.signal, (n, target, creating) =>
        window.confirm(
          (creating ? tr("新建备份 · ", "Create backup · ") : "") +
            target +
            "\n" +
            (push
              ? tr("向远端添加记录并替换远端偏好设置", "Add records and replace remote preferences")
              : tr(
                  "向本机添加记录并替换本机偏好设置",
                  "Add records and replace local preferences",
                )) +
            " (" +
            n +
            ")",
        ),
      );
      if (!result || controller.signal.aborted) return;
      if (result.backup) await restore(result.backup);
      setChoices([]);
      show(tr("同步成功", "Sync complete") + (gist && result.id ? ` · Gist ID ${result.id}` : ""));
    } catch (e) {
      if (e instanceof MultipleBackups) setChoices(e.choices);
      show(message(e));
    } finally {
      clearTimeout(timeout);
      pending.current = null;
      setBusy(false);
      setSecret("");
    }
  }
  return (
    <section className="panel stack sync">
      <h2>{tr("手动同步", "Manual sync")}</h2>
      <p>
        {tr(
          "同步训练记录和偏好设置，语言仅保存在此设备。按记录 ID 合并，不同步删除。凭据仅用于本次操作。数据未加密，请只使用可信服务。",
          "Sync history and preferences. Language stays on this device. Records merge by ID. Deletions do not propagate. Credentials are used once. Only use trusted providers. Files are not encrypted.",
        )}
      </p>
      <fieldset disabled={busy} className="stack">
        <label>
          {tr("服务", "Provider")}
          <select
            value={gist ? "gist" : "dav"}
            onChange={(e) => {
              choose(e.target.value === "gist");
              setSecret("");
              show("");
            }}
          >
            <option value="gist">GitHub Gist</option>
            <option value="dav">WebDAV</option>
          </select>
        </label>
        {gist ? (
          <>
            <p>
              {tr(
                "需要 Gists 读写权限。默认在当前账号查找 pitchlab.json，首次上传自动创建秘密 Gist。有链接的人可读取。请勿在多台设备同时上传。",
                "Grant Gists read/write access. Find pitchlab.json in this account or create a secret Gist on the first upload. Anyone with the link can read it. Upload from one device at a time.",
              )}
            </p>
            {choices.length > 0 && (
              <label>
                {tr("选择备份", "Select backup")}
                <select value={id} onChange={(e) => setId(e.target.value)}>
                  <option value="">{tr("请选择", "Choose one")}</option>
                  {choices.map((choice) => (
                    <option key={choice.id} value={choice.id}>
                      {choice.updated_at} · {choice.id}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <details>
              <summary>
                {tr("指定文件名或 Gist ID（可选）", "File name or Gist ID (optional)")}
              </summary>
              <label>
                {tr("文件名", "File name")}
                <input
                  value={name}
                  placeholder={defaultFile}
                  onChange={(e) => {
                    setName(e.target.value);
                    setChoices([]);
                    if (choices.length) setId("");
                    show("");
                  }}
                />
              </label>
              <label>
                Gist ID
                <input
                  placeholder={tr("自动查找", "Auto-detect")}
                  value={id}
                  onChange={(e) => {
                    setId(e.target.value);
                    setChoices([]);
                  }}
                />
              </label>
            </details>
          </>
        ) : (
          <>
            <p>
              {tr(
                "填写已有目录，默认使用 pitchlab.json，也可填写完整 .json 文件地址。使用 HTTPS 和 Basic 认证。目录需已存在，服务器需允许跨域读取、写入及 ETag。",
                "Enter a folder for pitchlab.json or a full .json file URL. Use HTTPS and Basic auth. The folder must exist. Allow cross-origin GET, PUT and ETag access.",
              )}
            </p>
            <label>
              WebDAV URL
              <input
                type="url"
                placeholder="https://example.org/dav/"
                value={url}
                onChange={(e) => setUrl(e.target.value)}
              />
            </label>
            <label>
              {tr("用户名", "Username")}
              <input value={user} onChange={(e) => setUser(e.target.value)} />
            </label>
          </>
        )}
        <label>
          {gist ? "GitHub token" : tr("应用密码", "App password")}
          <input
            key={String(gist)}
            type="password"
            autoComplete="off"
            value={secret}
            onChange={(e) => setSecret(e.target.value)}
          />
        </label>
        <div className="flex gap-3 flex-wrap">
          <Button disabled={!secret} onClick={() => run("push")}>
            {tr("上传到远端", "Upload")}
          </Button>
          <Button variant="outline" disabled={!secret} onClick={() => run("pull")}>
            {tr("从远端拉取", "Download")}
          </Button>
        </div>
      </fieldset>
      <output>{busy ? tr("同步中…", "Syncing…") : status}</output>
    </section>
  );
}
