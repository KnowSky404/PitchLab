import { z } from "zod";
import { decodeExchange, exchangeFile, mergeExchange } from "./exchange";
import { auth, bounded, type Destination, maxBytes } from "./sync";

export type ExchangeSnapshot = { content: string | null; tag: string | null };
const github = "https://api.github.com";

export function exchangeEndpoint(d: Destination): string {
  if (d.kind === "gist") {
    if (
      !/^[a-f0-9]{5,64}$/i.test(d.id) ||
      !/^[!-~]+$/.test(d.token) ||
      (d.name && d.name !== exchangeFile)
    )
      throw Error("destination");
    return `${github}/gists/${d.id}`;
  }

  // Check the literal address before URL can remove dot segments, empty
  // credentials or fragments, or silently reinterpret an abbreviated IP.
  const match = /^https:\/\/([A-Za-z0-9.-]{1,253})(?::([1-9]\d{0,4}))?(\/[A-Za-z0-9._~/-]*)?$/.exec(
    d.url,
  );
  if (
    !match ||
    !d.user ||
    d.user.includes(":") ||
    !d.password ||
    /[\p{Cc}\p{Cf}]/u.test(d.user + d.password)
  )
    throw Error("destination");
  const [, host, port, path = "/"] = match;
  const folder = path.endsWith(`/${exchangeFile}`) ? path.slice(0, -exchangeFile.length) : path;
  if (
    Number(port) > 65535 ||
    host
      .split(".")
      .some((label) => !/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(label)) ||
    folder.includes("//") ||
    folder.split("/").some((part) => part.endsWith(".") || /\.json$/i.test(part)) ||
    folder.split("/").at(-1)?.includes(".")
  )
    throw Error("destination");
  const url = URL.parse(d.url);
  if (!url || url.hostname !== host.toLowerCase()) throw Error("destination");
  url.pathname = (folder.endsWith("/") ? folder : `${folder}/`) + exchangeFile;
  return url.href;
}

const user = z.object({ id: z.number().int().positive() });
const gist = z.object({
  id: z.string(),
  owner: user,
  public: z.literal(false),
  truncated: z.literal(false).optional(),
  files: z.strictObject({
    [exchangeFile]: z.object({
      filename: z.literal(exchangeFile),
      truncated: z.literal(false),
      content: z.string(),
    }),
  }),
});

// Do not propagate JSON parser excerpts or schema diagnostics into the UI.
function payload(text: string) {
  try {
    return decodeExchange(text);
  } catch (error) {
    throw Error(error instanceof Error && error.message === "size" ? "size" : "invalid");
  }
}

function parse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    throw Error("invalid");
  }
}

function gistContent(text: string, id: string, owner: number): string {
  const result = gist.safeParse(parse(text));
  if (!result.success || result.data.id !== id || result.data.owner.id !== owner)
    throw Error("invalid");
  const content = result.data.files[exchangeFile].content;
  payload(content);
  return content;
}

type Method = "GET" | "PUT" | "PATCH" | "user";

function client(d: Destination, signal: AbortSignal) {
  const endpoint = exchangeEndpoint(d);
  const authorization = auth(d);
  const id = d.kind === "gist" ? d.id : null;

  async function request(method: Method, body?: string, conditions: Record<string, string> = {}) {
    const url = method === "user" ? `${github}/user` : endpoint;
    const writing = body !== undefined;
    signal.throwIfAborted();
    let response: Response;
    try {
      response = await fetch(url, {
        method: method === "user" ? "GET" : method,
        body,
        signal,
        redirect: "error",
        credentials: "omit",
        cache: "no-store",
        referrerPolicy: "no-referrer",
        headers: {
          Authorization: authorization,
          Accept: "application/json",
          ...(writing ? { "Content-Type": "application/json" } : {}),
          ...conditions,
        },
      });
      signal.throwIfAborted();
      if (response.redirected || (response.url && response.url !== url)) throw Error("invalid");
    } catch {
      if (writing) throw Error("uncertain");
      signal.throwIfAborted();
      throw Error("invalid");
    }
    const { status } = response;
    const absent = status === 404 && !id && !writing;
    if (status === 409 || status === 412) throw Error("conflict");
    if (status === 413) throw Error("size");
    if (status === 404 && !absent) throw Error("missing");
    if (!absent && status !== 200 && !(writing && !id && (status === 201 || status === 204))) {
      if (writing && ![400, 401, 403, 405, 415, 422].includes(status)) throw Error("uncertain");
      throw Error(`HTTP ${status}`);
    }
    // Preserve a BOM so that neither a nonempty 404 nor a changed file can
    // appear byte-identical after decoding. Bound GitHub's outer JSON too.
    const limit = method === "user" ? 64000 : id ? 3 * maxBytes : maxBytes;
    try {
      if (response.headers.get("Content-Type")?.toLowerCase().includes("html"))
        throw Error("invalid");
      const text = response.body
        ? await bounded(response, limit, { signal, preserveBOM: true })
        : "";
      signal.throwIfAborted();
      if (absent && text) throw Error("invalid");
      return { text, absent, tag: response.headers.get("ETag") };
    } catch (error) {
      if (writing) throw Error("uncertain");
      signal.throwIfAborted();
      throw Error(error instanceof Error && error.message === "size" ? "size" : "invalid");
    }
  }

  async function read() {
    if (id) {
      const result = user.safeParse(parse((await request("user")).text));
      if (!result.success) throw Error("invalid");
      const owner = result.data.id;
      const content = gistContent((await request("GET")).text, id, owner);
      return { content, tag: null, owner };
    }
    const { text, absent, tag } = await request("GET");
    if (absent) return { content: null, tag: null, owner: null };
    payload(text);
    return { content: text, tag, owner: null };
  }

  return { id, read, request };
}

export async function readExchange(d: Destination, signal: AbortSignal): Promise<ExchangeSnapshot> {
  const { content, tag } = await client(d, signal).read();
  return { content, tag };
}

export async function writeExchange(
  d: Destination,
  snapshot: ExchangeSnapshot,
  content: string,
  signal: AbortSignal,
): Promise<void> {
  signal.throwIfAborted();
  const { id, read, request } = client(d, signal);
  const { content: previous, tag } = snapshot;
  const rows = payload(content);
  if (previous !== null && mergeExchange(rows, payload(previous)).length !== rows.length)
    throw Error("conflict");

  if (id) {
    if (previous === null) throw Error("missing");
    // GitHub has no atomic conditional PATCH. Check the same account and
    // exact original bytes just before writing. Never follow raw file URLs.
    const fresh = await read();
    if (fresh.content !== previous || fresh.owner === null) throw Error("conflict");
    const patch = JSON.stringify({ files: { [exchangeFile]: { content } } });
    const saved = await request("PATCH", patch);
    try {
      if (
        gistContent(saved.text, id, fresh.owner) !== content ||
        gistContent((await request("GET")).text, id, fresh.owner) !== content
      )
        throw Error("uncertain");
    } catch {
      throw Error("uncertain");
    }
    return;
  }

  const condition: Record<string, string> = {};
  if (previous === null) condition["If-None-Match"] = "*";
  else {
    if (!tag || !/^"[!#-~]+"$/.test(tag)) throw Error("etag");
    condition["If-Match"] = tag;
  }
  const saved = await request("PUT", content, condition);
  try {
    if ((saved.text && saved.text !== content) || (await read()).content !== content)
      throw Error("uncertain");
  } catch {
    throw Error("uncertain");
  }
}
