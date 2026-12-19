import { z } from "zod";
import { identity } from "./exchange";
import type { TrainingRecord as Session } from "./schema";
import { parseRecord, settingsSchema, type Settings } from "./schema";

export type Backup = {
  schemaVersion: 1 | 2;
  syncVersion: 1 | 2;
  sessions: Session[];
  settings: Settings;
};
export type Destination =
  | { kind: "gist"; id: string; token: string; name?: string }
  | { kind: "dav"; url: string; user: string; password: string };
export const defaultFile = "pitchlab.json";
type Gist = Extract<Destination, { kind: "gist" }>;
function gistFile(d: Gist) {
  const name = d.name?.trim() || defaultFile;
  if (!/^[\p{L}\p{N}_-][\p{L}\p{N}_. -]{0,79}\.json$/u.test(name)) throw Error("filename");
  return name;
}
export class MultipleBackups extends Error {
  constructor(readonly choices: { id: string; updated_at?: string }[]) {
    super("multiple");
  }
}
export const maxBytes = 950000;
const schema = z.strictObject({
  schemaVersion: z.literal([1, 2]),
  syncVersion: z.literal([1, 2]),
  sessions: z.array(z.unknown()),
  settings: settingsSchema,
});
// Use the same UUID comparison as reviewed deletion, without rewriting source IDs.
function sessionIndex(sessions: Session[]) {
  const index = new Map<string, Session>();
  for (const session of sessions) {
    const key = identity(session.sessionId);
    const prior = index.get(key);
    if (prior) throw Error(prior.sessionId === session.sessionId ? "invalid" : "conflict");
    index.set(key, session);
  }
  return index;
}
export function parseBackup(input: unknown): Backup {
  const data = schema.parse(input);
  const sessions = data.sessions.map(parseRecord);
  if (
    data.schemaVersion !== data.syncVersion ||
    (data.schemaVersion === 1 && sessions.some((s) => s.schemaVersion !== 1))
  )
    throw Error("version");
  sessionIndex(sessions);
  return { ...data, sessions };
}
// Never pick a winner for two different measurements sharing an identifier.
export function additions(existing: Session[], incoming: Session[]) {
  const index = sessionIndex(existing);
  return incoming.filter((s) => {
    const key = identity(s.sessionId);
    const old = index.get(key);
    if (!old) {
      index.set(key, s);
      return true;
    }
    if (old.sessionId !== s.sessionId) throw Error("conflict");
    if (JSON.stringify(parseRecord(old)) !== JSON.stringify(parseRecord(s)))
      throw Error("conflict");
    return false;
  });
}
export function endpoint(d: Destination) {
  if (d.kind === "gist") {
    gistFile(d);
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
    !d.url.trim() ||
    !d.user ||
    d.user.includes(":") ||
    !d.password
  )
    throw Error("destination");
  if (!/\.json$/i.test(u.pathname)) {
    if (!u.pathname.endsWith("/")) u.pathname += "/";
    u.pathname += defaultFile;
  }
  return u.href;
}
export function auth(d: Destination) {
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
  page?: number,
) {
  const url = new URL(endpoint(d));
  if (page) url.searchParams.set("page", String(page));
  const response = await fetch(url.href, {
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
export async function bounded(
  response: Response,
  limit: number,
  options: { signal?: AbortSignal; preserveBOM?: boolean } = {},
) {
  const reader = response.body?.getReader();
  if (!reader) throw Error("invalid");
  let size = 0,
    text = "";
  const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: options.preserveBOM });
  for (;;) {
    const { done, value } = await reader.read();
    options.signal?.throwIfAborted();
    if (done) return text + decoder.decode();
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      throw Error("size");
    }
    text += decoder.decode(value, { stream: true });
  }
}
// GET /gists lists the authenticated account. Never forward credentials to a Link URL.
const listing = z.array(
  z.object({
    id: z.string().regex(/^[0-9a-f]{5,64}$/i),
    public: z.boolean(),
    updated_at: z.string().optional(),
    files: z.record(z.string(), z.unknown()),
    truncated: z.boolean().optional(),
  }),
);
async function discover(d: Gist, signal: AbortSignal): Promise<Gist> {
  const name = gistFile(d);
  const matches = new Map<string, { id: string; updated_at?: string }>();
  for (let page = 1; page <= 100; page++) {
    const res = await request(d, signal, "GET", undefined, {}, page);
    const entries = listing.parse(JSON.parse(await bounded(res, 3 * maxBytes)));
    for (const item of entries) {
      if (item.public) continue;
      if (item.truncated) throw Error("incomplete");
      if (Object.hasOwn(item.files, name))
        matches.set(item.id, { id: item.id, updated_at: item.updated_at });
    }
    // GitHub's default page size is 30. Also handle an unexposed Link header.
    if (entries.length < 30 && !res.headers.get("link")?.includes('rel="next"')) {
      const choices = [...matches.values()];
      if (choices.length > 1) throw new MultipleBackups(choices);
      return { ...d, id: choices[0]?.id ?? "" };
    }
  }
  throw Error("incomplete");
}
async function read(d: Destination, signal: AbortSignal) {
  const res = await request(d, signal);
  if (res.status === 404) return null;
  const tag = res.headers.get("ETag");
  let content: string;
  if (d.kind === "gist") {
    const gist = JSON.parse(await bounded(res, 3 * maxBytes));
    const file = gist.files?.[gistFile(d)];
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
  destination: Destination,
  local: Backup,
  action: "push" | "pull",
  signal: AbortSignal,
  confirm: (count: number, target: string, creating: boolean) => boolean,
) {
  const d =
    destination.kind === "gist" && !destination.id
      ? await discover(destination, signal)
      : destination;
  const url = endpoint(d);
  const filename = d.kind === "gist" ? gistFile(d) : defaultFile;
  const target = d.kind === "gist" ? [d.id, filename].filter(Boolean).join(" / ") : url;
  const create = d.kind === "gist" && !d.id;
  if (create && action === "pull") throw Error("missing");
  const remote = create ? null : await read(d, signal);
  if (action === "pull") {
    if (!remote) throw Error("HTTP 404");
    const count = additions(local.sessions, remote.data.sessions).length;
    return confirm(count, target, false) ? { backup: remote.data } : null;
  }
  const previous = remote?.data.sessions ?? [];
  const fresh = additions(previous, local.sessions);
  const v = remote?.data.syncVersion === 2 || local.syncVersion === 2 ? 2 : 1;
  const content = JSON.stringify({
    ...local,
    syncVersion: v,
    schemaVersion: v,
    sessions: [...previous, ...fresh],
  });
  checkSize(content);
  if (!confirm(fresh.length, target, !remote)) return null;
  if (d.kind === "gist") {
    if (create && (await discover(d, signal)).id) throw Error("conflict");
    // GitHub Gists do not guarantee conditional PATCH. Detect changes during confirmation.
    if (remote && (await read(d, signal))?.content !== remote.content) throw Error("conflict");
    const r = await request(
      d,
      signal,
      create ? "POST" : "PATCH",
      JSON.stringify({
        ...(create ? { public: false, description: "PitchLab backup" } : {}),
        files: { [filename]: { content } },
      }),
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
