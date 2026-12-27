import { local } from "../i18n/localResults";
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
import { decodeExchange, encodeExchange, exchangeFile } from "../storage/exchange";
import { exchangeEndpoint, readExchange, writeExchange } from "../storage/exchangeProvider";
function message(e: unknown) {
  const code = e instanceof Error ? e.message : "";
  if (code === "uncertain")
    return tr(
      "上传结果未知，请检查远端文件后再操作。",
      "Upload unverified. Inspect the remote file before retrying.",
    );
  if (code === "exchangeMissing")
    return tr("未找到跨平台文件，请检查目标。", "Shared file missing. Check the destination.");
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
  return null;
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
    [status, show] = useState<string | null>("");
  const pending = useRef<AbortController | null>(null);
  const {
    snapshot,
    restore,
    directionSnapshot,
    confirmDirection,
    syncRestore,
    resetSyncRestore,
    historyWarning,
  } = useData();
  const restoring = syncRestore === "saving" || syncRestore === "refreshing";
  const locked = busy || restoring;
  function resetStatus() {
    resetSyncRestore();
    show("");
  }
  function outcome() {
    if (syncRestore === "saving") return tr("正在保存到本机…", "Saving on this device…");
    if (syncRestore === "failed")
      return status
        ? [tr("未写入本机。", "No local changes were saved."), status].join(" ")
        : tr(
            "同步失败，未写入本机。请重新加载页面，核对记录和本机存储权限。",
            "Sync failed. No local changes were saved. Reload the page and check records and storage permissions.",
          );
    if (syncRestore) {
      if (syncRestore === "unverified" || historyWarning === "unverified")
        return tr(
          "已保存到本机，记录列表未核实。请重新加载页面核对记录。刷新列表无需再次下载。",
          "Saved on this device. History could not be verified. Reload the page to check records. No need to download again to refresh the list.",
        );
      if (syncRestore === "refreshing" || historyWarning === "pending")
        return tr("已保存到本机，正在刷新记录…", "Saved on this device. Refreshing history…");
      return syncRestore === "shared"
        ? tr("已保存到训练记录的跨平台分区。", "Saved in the shared section of History.")
        : tr("同步成功", "Sync complete");
    }
    if (busy) return tr("同步中…", "Syncing…");
    return (
      status ??
      tr(
        "同步失败，请检查网络、跨域权限、私密性和备份格式。",
        "Sync failed. Check network, CORS, secret Gist visibility and backup format.",
      )
    );
  }
  const [shared, setShared] = useState(false);
  async function exchange(dest: Destination, push: boolean, signal: AbortSignal) {
    const target = exchangeEndpoint(dest);
    const local = await directionSnapshot();
    const original = encodeExchange(local.rows);
    const remote = await readExchange(dest, signal);
    if (!push && remote.content === null) throw Error("exchangeMissing");
    const text = remote.content ?? encodeExchange([]);
    const incoming = decodeExchange(text);
    const merged = local.union(incoming);
    const content = encodeExchange(merged);
    const n = merged.length - (push ? incoming.length : local.rows.length);
    const excluded = local.excluded
      ? tr("无法无损转换，保留在 Web 的旧记录", "Unsupported legacy records kept on Web") +
        " · " +
        local.excluded
      : "";
    signal.throwIfAborted();
    if (!n) {
      show([tr("没有待添加的记录。", "No records to add."), excluded].join(" "));
      return;
    }
    const rows = push ? local.rows : incoming;
    const full = rows.filter((row) => row.kind === "web-trials").length;
    if (
      !window.confirm(
        [
          push
            ? tr("确认上传音高辨别记录？", "Confirm Pitch Direction upload?")
            : tr("确认下载音高辨别记录？", "Confirm Pitch Direction download?"),
          target,
          dest.kind === "gist" ? exchangeFile : "",
          remote.content === null
            ? tr("将新建跨平台文件。", "A new shared file will be created.")
            : "",
          tr("本机 / 远端 / 新增", "Local / remote / additions") +
            " · " +
            [local.rows.length, incoming.length, n].join(" / "),
          tr("来源中的逐题记录 / 仅摘要", "Source full trials / summaries") +
            " · " +
            full +
            " / " +
            (rows.length - full),
          excluded,
          tr("仅合并记录，偏好设置不变。", "Merge records only. Preferences stay unchanged."),
        ]
          .filter(Boolean)
          .join("\n"),
      )
    )
      return;
    signal.throwIfAborted();
    if (!push) {
      const check = await readExchange(dest, signal);
      if (check.content !== remote.content || check.tag !== remote.tag) throw Error("conflict");
    }
    await confirmDirection(original, text, !push, signal);
    if (push) {
      await writeExchange(dest, remote, content, signal);
      show(tr("上传完成，已回读核对。", "Upload verified."));
    }
  }
  useEffect(() => () => pending.current?.abort(), []);
  async function run(action: "push" | "pull") {
    if (pending.current || restoring) return;
    const controller = new AbortController();
    pending.current = controller;
    const timeout = setTimeout(() => controller.abort(), 45000);
    setBusy(true);
    resetStatus();
    const dest: Destination = gist
      ? { kind: "gist", token: secret, id: id.trim(), name }
      : { kind: "dav", url: url.trim(), user, password: secret };
    try {
      const origin = shared
        ? exchangeEndpoint(dest)
        : dest.kind === "gist"
          ? new URL(endpoint(dest)).origin
          : endpoint(dest);
      if (
        !window.confirm(
          `${tr("确认向以下站点发送凭据并检查备份？", "Send credentials and check the backup at this site?")}\n${origin}`,
        )
      )
        return;
      if (shared) {
        try {
          await exchange(dest, action === "push", controller.signal);
        } catch (e) {
          if (e instanceof Error && e.message === "missing") throw Error("exchangeMissing");
          throw e;
        }
        return;
      }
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
      if (push)
        show(
          tr("同步成功", "Sync complete") + (gist && result.id ? ` · Gist ID ${result.id}` : ""),
        );
    } catch (e) {
      if (e instanceof MultipleBackups) setChoices(e.choices);
      if (shared && e instanceof Error && e.message === "size") {
        show(
          tr(
            "交换文件超过 950 KB 或 5,000 条记录的限制。",
            "Exchange exceeds 950 KB or 5,000 records.",
          ),
        );
      } else show(message(e));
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
      <small>{local.scope}</small>
      <label className="exchange-option">
        <input
          type="checkbox"
          checked={shared}
          disabled={locked}
          onChange={(e) => {
            setShared(e.target.checked);
            setSecret("");
            setChoices([]);
            setName("");
            setId("");
            setUrl("");
            setUser("");
            resetStatus();
          }}
        />{" "}
        {tr("与 Apple 交换音高辨别记录", "Exchange Pitch Direction with Apple")}
      </label>
      {shared ? (
        <p>
          {tr(
            "仅传输已完成的音高辨别记录，包括之前导入的记录。保留 Web 逐题数据与 Apple 成绩摘要，不含声乐训练和偏好。请使用单独的明文文件。凭据仅用于本次操作。",
            "Transfer completed Pitch Direction records including prior imports. Preserve Web trials and Apple summaries. No vocal history or preferences. Use a dedicated plaintext file. Credentials are used once.",
          )}{" "}
          <code>{exchangeFile}</code>
        </p>
      ) : (
        <p>
          {tr(
            "同步训练记录和偏好设置，语言仅保存在此设备。按记录 ID 合并，不同步删除。凭据仅用于本次操作。数据未加密，请只使用可信服务。",
            "Sync history and preferences. Language stays on this device. Records merge by ID. Deletions do not propagate. Credentials are used once. Only use trusted providers. Files are not encrypted.",
          )}
        </p>
      )}
      <fieldset disabled={locked} className="stack">
        <label>
          {tr("服务", "Provider")}
          <select
            value={gist ? "gist" : "dav"}
            onChange={(e) => {
              choose(e.target.value === "gist");
              setSecret("");
              resetStatus();
            }}
          >
            <option value="gist">GitHub Gist</option>
            <option value="dav">WebDAV</option>
          </select>
        </label>
        {gist ? (
          shared ? (
            <>
              <p>
                {tr(
                  "使用自己的专用秘密 Gist，仅含上述文件。拥有链接即可读取明文及历史版本。请勿同时写入，多设备修改可能丢失。空文件模板",
                  "Use your own secret Gist with only this file. Anyone with the link can read plaintext and revisions. Concurrent edits can be lost. Empty file template",
                )}
              </p>
              <code style={{ overflowWrap: "anywhere" }}>{encodeExchange([])}</code>
              <label>
                Gist ID
                <input value={id} onChange={(e) => setId(e.target.value)} />
              </label>
            </>
          ) : (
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
                      resetStatus();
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
          )
        ) : (
          <>
            <p>
              {shared
                ? tr(
                    "填写可信的 HTTPS 文件夹，使用 Basic 认证，允许跨域访问和强 ETag 条件写入。",
                    "Use a trusted HTTPS folder with Basic authentication, CORS and strong conditional ETags.",
                  )
                : tr(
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
            {shared ? tr("预览上传", "Preview upload") : tr("上传到远端", "Upload")}
          </Button>
          <Button variant="outline" disabled={!secret} onClick={() => run("pull")}>
            {shared ? tr("预览下载", "Preview download") : tr("从远端拉取", "Download")}
          </Button>
        </div>
      </fieldset>
      <output>{outcome()}</output>
    </section>
  );
}
