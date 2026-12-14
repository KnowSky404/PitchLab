import { useState, useEffect, useRef } from "react";
import { useData } from "../app/data";
import { Button } from "../components/Button";
import { tr } from "../i18n/locale";
import { endpoint, transfer, type Destination } from "../storage/sync";
function message(e: unknown) {
  const code = e instanceof Error ? e.message : "";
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
      ? { kind: "gist", token: secret, id: id.trim() }
      : { kind: "dav", url: url.trim(), user, password: secret };
    try {
      const origin = new URL(endpoint(dest)).origin;
      if (
        !window.confirm(
          `${tr("确认向以下站点发送凭据并检查备份？", "Send credentials and check the backup at this site?")}\n${origin}`,
        )
      )
        return;
      const local = await snapshot();
      const push = action === "push";
      const target = gist ? id || tr("新建秘密 Gist", "New secret Gist") : url;
      const result = await transfer(dest, local, action, controller.signal, (n) =>
        window.confirm(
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
      else if (gist && result.id) setId(result.id);
      show(tr("同步成功", "Sync complete") + (gist && result.id ? ` · Gist ID ${result.id}` : ""));
    } catch (e) {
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
                "需要 Gists 读写权限。留空 ID 可上传到新秘密 Gist，请保存返回的 ID。有链接的人可读取。请勿在多台设备同时上传。",
                "Grant Gists read/write access. Leave the ID blank to create a secret Gist. Save its ID. Anyone with the link can read it. Upload from one device at a time.",
              )}
            </p>
            <label>
              Gist ID
              <input value={id} onChange={(e) => setId(e.target.value)} />
            </label>
          </>
        ) : (
          <>
            <p>
              {tr(
                "文件路径需以 /pitchlab.json 结尾。使用 HTTPS 和 Basic 认证。目录需已存在，服务器需允许跨域读取、写入及 ETag。",
                "End the URL with /pitchlab.json. Use HTTPS and Basic auth. The folder must exist. Allow cross-origin GET, PUT and ETag access.",
              )}
            </p>
            <label>
              WebDAV URL
              <input
                type="url"
                placeholder="https://example.org/dav/pitchlab.json"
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
          <Button
            variant="outline"
            disabled={!secret || (gist && !id.trim())}
            onClick={() => run("pull")}
          >
            {tr("从远端拉取", "Download")}
          </Button>
        </div>
      </fieldset>
      <output>{busy ? tr("同步中…", "Syncing…") : status}</output>
    </section>
  );
}
