import { z } from "zod";
import type { Session } from "../domain/training/session";
import { parseSession, settingsSchema, type Settings } from "./schema";

export type Backup = { schemaVersion: 1; syncVersion: 1; sessions: Session[]; settings: Settings };
export type Destination =
  | { kind: "gist"; id: string; token: string }
  | { kind: "dav"; url: string; user: string; password: string };
const filename = "pitchlab.json";
const maxBytes = 950000;
const schema = z.strictObject({
  schemaVersion: z.literal(1),
  syncVersion: z.literal(1),
  sessions: z.array(z.unknown()),
  settings: settingsSchema,
});
export function parseBackup(input: unknown): Backup {
  const data = schema.parse(input);
  const sessions = data.sessions.map(parseSession);
  if (new Set(sessions.map((s) => s.sessionId)).size !== sessions.length) throw Error("invalid");
  return { ...data, sessions };
}
// Never pick a winner for two different measurements sharing an identifier.
export function additions(existing: Session[], incoming: Session[]) {
  const index = new Map(existing.map((s) => [s.sessionId, s]));
  return incoming.filter((s) => {
    const old = index.get(s.sessionId);
    if (!old) return true;
    if (JSON.stringify(parseSession(old)) !== JSON.stringify(parseSession(s)))
      throw Error("conflict");
    return false;
  });
}
export function endpoint(d: Destination) {
  if (d.kind === "gist") {
    if (!d.token.trim() || (d.id && !/^[0-9a-f]{5,64}$/i.test(d.id))) throw Error("destination");
    return `https://api.github.com/gists${d.id ? `/${d.id}` : ""}`;
  }
  const u = new URL(d.url);
  if (
    u.protocol !== "https:" ||
    u.username ||
    u.password ||
    u.search ||
    u.hash ||
    !u.pathname.endsWith(`/${filename}`) ||
    !d.user ||
    d.user.includes(":") ||
    !d.password
  )
    throw Error("destination");
  return u.href;
}
function auth(d: Destination) {
  if (d.kind === "gist") return `Bearer ${d.token.trim()}`;
  const bytes = new TextEncoder().encode(`${d.user}:${d.password}`);
  return `Basic ${btoa(Array.from(bytes, (b) => String.fromCharCode(b)).join(""))}`;
}
async function request(
  d: Destination,
  signal: AbortSignal,
  method = "GET",
  body?: string,
  conditions: Record<string, string> = {},
) {
  const response = await fetch(endpoint(d), {
    method,
    body,
    signal,
    redirect: "error",
    credentials: "omit",
    cache: "no-store",
    referrerPolicy: "no-referrer",
    headers: {
      Authorization: auth(d),
      Accept: "application/json",
      ...(body ? { "Content-Type": "application/json" } : {}),
      ...conditions,
    },
  });
  if (!response.ok && !(method === "GET" && response.status === 404 && d.kind === "dav"))
    throw Error(`HTTP ${response.status}`);
  return response;
}
function checkSize(text: string) {
  if (new TextEncoder().encode(text).length > maxBytes) throw Error("size");
}
async function bounded(response: Response, limit: number) {
  const reader = response.body?.getReader();
  if (!reader) throw Error("invalid");
  let size = 0,
    text = "";
  const decoder = new TextDecoder("utf-8", { fatal: true });
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return text + decoder.decode();
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      throw Error("size");
    }
    text += decoder.decode(value, { stream: true });
  }
}
async function read(d: Destination, signal: AbortSignal) {
  const res = await request(d, signal);
  if (res.status === 404) return null;
  const tag = res.headers.get("ETag");
  let content: string;
  if (d.kind === "gist") {
    const gist = JSON.parse(await bounded(res, 3 * maxBytes));
    const file = gist.files?.[filename];
    if (
      gist.public !== false ||
      gist.id !== d.id ||
      !file ||
      file.truncated ||
      typeof file.content !== "string"
    )
      throw Error("invalid");
    content = file.content;
  } else content = await bounded(res, maxBytes);
  checkSize(content);
  return { data: parseBackup(JSON.parse(content)), tag, content };
}
export async function transfer(
  d: Destination,
  local: Backup,
  action: "push" | "pull",
  signal: AbortSignal,
  confirm: (count: number) => boolean,
) {
  const url = endpoint(d);
  const create = d.kind === "gist" && !d.id;
  if (create && action === "pull") throw Error("destination");
  const remote = create ? null : await read(d, signal);
  if (action === "pull") {
    if (!remote) throw Error("HTTP 404");
    const count = additions(local.sessions, remote.data.sessions).length;
    return confirm(count) ? { backup: remote.data } : null;
  }
  const previous = remote?.data.sessions ?? [];
  const fresh = additions(previous, local.sessions);
  const content = JSON.stringify({ ...local, sessions: [...previous, ...fresh] });
  checkSize(content);
  if (!confirm(fresh.length)) return null;
  if (d.kind === "gist") {
    // GitHub Gists do not guarantee conditional PATCH. Detect changes during confirmation.
    if (remote && (await read(d, signal))?.content !== remote.content) throw Error("conflict");
    const r = await request(
      d,
      signal,
      create ? "POST" : "PATCH",
      JSON.stringify({ ...(create ? { public: false } : {}), files: { [filename]: { content } } }),
    );
    const result = JSON.parse(await bounded(r, 3 * maxBytes));
    if (
      result.public !== false ||
      typeof result.id !== "string" ||
      (!create && d.id !== result.id) ||
      result.files?.[filename]?.content !== content
    )
      throw Error("invalid");
    return { id: result.id as string };
  }
  if (remote && (!remote.tag || !/^"[^"]+"$/.test(remote.tag))) throw Error("etag");
  const headers: Record<string, string> = remote?.tag
    ? { "If-Match": remote.tag }
    : { "If-None-Match": "*" };
  await request(d, signal, "PUT", content, headers);
  if ((await read(d, signal))?.content !== content) throw Error("verify");
  return { id: url };
}
