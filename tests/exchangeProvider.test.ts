import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { readFileSync } from "node:fs";
import { exchangeEndpoint, readExchange, writeExchange } from "../src/storage/exchangeProvider";

const file = "pitchlab-direction.json";
const empty = '{"entries":[],"format":"pitchlab-direction","version":1}';
const fixture = readFileSync(
  new URL("../shared/test-vectors/direction-exchange-v1.txt", import.meta.url),
  "utf8",
);
const folder = "https://example.invalid:8443/dav/";
const dav = { kind: "dav", url: folder, user: "demo", password: "synthetic" } as const;
const gist = { kind: "gist", id: "abcde", token: "synthetic" } as const;
const owner = () => Response.json({ id: 42 });
function document(content = empty) {
  return {
    id: gist.id,
    owner: { id: 42 },
    public: false,
    files: {
      [file]: {
        filename: file,
        truncated: false,
        content,
        raw_url: "https://untrusted.invalid/raw",
      },
    },
  };
}
const signal = new AbortController().signal;
const preview = { content: empty, tag: '"v1"' };
const missing = { content: null, tag: null };
const status = (code: number) => new Response(null, { status: code });

// A surprise request must fail locally even when a script runs out of replies.
function offline() {
  return spyOn(globalThis, "fetch").mockRejectedValue(Error("unexpected request"));
}
let http: ReturnType<typeof offline>;
beforeEach(() => {
  http = offline();
});
afterEach(() => {
  http.mockRestore();
});
function replies(...responses: Response[]) {
  for (const res of responses) http.mockResolvedValueOnce(res);
}

test("only canonical dedicated endpoints can receive credentials", () => {
  for (const url of [folder.slice(0, -1), folder, folder + file])
    expect(exchangeEndpoint({ ...dav, url })).toBe(folder + file);
  expect(exchangeEndpoint({ ...dav, url: "https://192.0.2.1" })).toBe(`https://192.0.2.1/${file}`);
  for (const url of [
    "http://example.invalid",
    "https://name:pass@example.invalid",
    "https://@example.invalid",
    "https://127.1",
    "https://0177.0.0.1",
    "https://2130706433",
    "https://0x7f000001",
    "https://example.invalid:0",
    "https://example.invalid:65536",
    "https://%65xample.invalid",
    ...[
      "?x",
      "#",
      "../",
      "./",
      "%2e%2e/",
      "%252F",
      "/path",
      "\\other",
      "pitchlab.json",
      "pitchlab-apple-history.json",
      `${file}/`,
      "custom.txt",
    ].map((path) => folder + path),
  ])
    expect(() => exchangeEndpoint({ ...dav, url })).toThrow("destination");
  for (const d of [
    { ...gist, id: "" },
    { ...gist, id: "../abcde" },
    { ...gist, name: "pitchlab.json" },
    { ...gist, token: "bad\r\nheader" },
    { ...dav, user: "name:other" },
    { ...dav, password: "" },
  ])
    expect(() => exchangeEndpoint(d)).toThrow("destination");
  expect(http).not.toHaveBeenCalled();
});

test("Gist rechecks owner and bytes, sends one PATCH and independently verifies the saved file", async () => {
  const old = () => Response.json(document());
  const saved = () => Response.json(document(fixture));
  replies(owner(), old(), owner(), old(), saved(), saved());
  const snapshot = await readExchange(gist, signal);
  expect(snapshot).toEqual({ content: empty, tag: null });
  await writeExchange(gist, snapshot, fixture, signal);
  const user = "https://api.github.com/user",
    url = "https://api.github.com/gists/abcde";
  const calls = http.mock.calls;
  expect(calls.map(([target]) => target)).toEqual([user, url, user, url, url, url]);
  expect(calls.map(([, init]) => init?.method)).toEqual([
    "GET",
    "GET",
    "GET",
    "GET",
    "PATCH",
    "GET",
  ]);
  for (const [, init] of calls) {
    expect(init).toMatchObject({
      credentials: "omit",
      redirect: "error",
      referrerPolicy: "no-referrer",
      cache: "no-store",
      signal,
    });
    expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer synthetic");
  }
  expect(JSON.parse(String(calls[4][1]?.body))).toEqual({
    files: { [file]: { content: fixture } },
  });
});

test("Gist rejects missing, mixed, foreign, public, truncated and raw-only files", async () => {
  const doc = document();
  const target = doc.files[file];
  for (const bad of [
    { ...doc, public: true },
    { ...doc, id: "fedcb" },
    { ...doc, owner: { id: 43 } },
    { ...doc, truncated: true },
    { ...doc, files: { ...doc.files, "pitchlab.json": target } },
    ...[
      { truncated: true },
      { content: undefined },
      { filename: "pitchlab.json" },
      { content: '{"syncVersion":2}' },
    ].map((change) => ({ ...doc, files: { [file]: { ...target, ...change } } })),
  ]) {
    replies(owner(), Response.json(bad));
    await expect(readExchange(gist, signal)).rejects.toThrow("invalid");
  }
  replies(
    owner(),
    status(404),
    Response.json({ id: 0 }),
    owner(),
    Response.json(document("x".repeat(950001))),
  );
  await expect(readExchange(gist, signal)).rejects.toThrow("missing");
  await expect(readExchange(gist, signal)).rejects.toThrow("invalid");
  await expect(readExchange(gist, signal)).rejects.toThrow("size");
  await expect(writeExchange(gist, missing, fixture, signal)).rejects.toThrow("missing");
  for (const [url, init] of http.mock.calls) {
    expect(["https://api.github.com/user", "https://api.github.com/gists/abcde"]).toContain(
      String(url),
    );
    expect(init?.method).toBe("GET");
  }
});

test("Gist preview invalidation includes byte-only changes; ambiguous writes never retry", async () => {
  replies(owner(), Response.json(document(`${empty}\n`)));
  await expect(writeExchange(gist, preview, fixture, signal)).rejects.toThrow("conflict");
  expect(http.mock.calls.map(([, init]) => init?.method)).toEqual(["GET", "GET"]);
  for (const results of [
    [Response.json({ ...document(fixture), public: true })],
    [Response.json(document(fixture)), Response.json(document(fixture.trimEnd()))],
    [status(503)],
    [],
  ]) {
    http.mockClear();
    replies(owner(), Response.json(document()), ...results);
    await expect(writeExchange(gist, preview, fixture, signal)).rejects.toThrow("uncertain");
    expect(http.mock.calls.filter(([, init]) => init?.method === "PATCH")).toHaveLength(1);
  }
});

test("WebDAV creates only on an empty 404 and requires exact readback for both write paths", async () => {
  for (const create of [true, false]) {
    http.mockClear();
    replies(
      create ? status(404) : new Response(empty, { headers: { ETag: preview.tag } }),
      status(create ? 201 : 204),
      new Response(fixture),
    );
    const snapshot = await readExchange(dav, signal);
    expect(snapshot).toEqual(create ? missing : preview);
    await writeExchange(dav, snapshot, fixture, signal);
    expect(http.mock.calls.map(([, init]) => init?.method)).toEqual(["GET", "PUT", "GET"]);
    for (const [url, init] of http.mock.calls) {
      expect(url).toBe(folder + file);
      expect(new Headers(init?.headers).get("Authorization")).toBe(
        `Basic ${btoa("demo:synthetic")}`,
      );
    }
    const put = http.mock.calls[1][1];
    expect(put?.body).toBe(fixture);
    const headers = new Headers(put?.headers);
    expect(headers.get("If-None-Match")).toBe(create ? "*" : null);
    expect(headers.get("If-Match")).toBe(create ? null : preview.tag);
  }
});

test("WebDAV rejects misleading 404s, unsafe response types, redirects, partial bodies and excessive bytes", async () => {
  for (const [response, error] of [
    [new Response(" ", { status: 404 }), "invalid"],
    [new Response("\uFEFF", { status: 404 }), "invalid"],
    [new Response(null, { status: 404, headers: { "content-type": "text/html" } }), "invalid"],
    [new Response("<html>login</html>"), "invalid"],
    [new Response(new Uint8Array([0xff])), "invalid"],
    [new Response("音".repeat(316667)), "size"],
    [status(401), "HTTP 401"],
    [status(302), "HTTP 302"],
    [status(206), "HTTP 206"],
  ] as const) {
    replies(response);
    await expect(readExchange(dav, signal)).rejects.toThrow(error);
  }
});

test("invalid or destructive payloads and weak validators never reach a provider", async () => {
  for (const tag of [null, "weak", "*", 'W/"weak"', '"a","b"', '"line\r\nbreak"'])
    await expect(writeExchange(dav, { ...preview, tag }, fixture, signal)).rejects.toThrow("etag");
  for (const d of [dav, gist]) {
    const full = { ...preview, content: fixture };
    await expect(writeExchange(d, full, empty, signal)).rejects.toThrow("conflict");
    const changed = fixture.replace(String.raw`\"correct\":8`, String.raw`\"correct\":7`);
    await expect(writeExchange(d, full, changed, signal)).rejects.toThrow("conflict");
    await expect(writeExchange(d, preview, "{}", signal)).rejects.toThrow("invalid");
    await expect(writeExchange(d, preview, "x".repeat(950001), signal)).rejects.toThrow("size");
    await expect(writeExchange(d, { ...preview, content: "bad" }, fixture, signal)).rejects.toThrow(
      "invalid",
    );
  }
  expect(http).not.toHaveBeenCalled();
});

test("explicit WebDAV conflicts differ from unverified outcomes", async () => {
  for (const code of [409, 412]) {
    replies(status(code));
    await expect(writeExchange(dav, preview, fixture, signal)).rejects.toThrow("conflict");
  }
  for (const results of [
    [status(204), new Response(fixture.trimEnd())],
    [status(204), status(401)],
    [new Response(empty)],
    [status(202)],
    [status(500)],
    [],
  ]) {
    http.mockClear();
    replies(...results);
    await expect(writeExchange(dav, preview, fixture, signal)).rejects.toThrow("uncertain");
    expect(http.mock.calls.filter(([, init]) => init?.method === "PUT")).toHaveLength(1);
  }
});

test("cancellation before a request prevents it; cancellation after PUT is unverified", async () => {
  const cancelled = AbortSignal.abort();
  await expect(readExchange(gist, cancelled)).rejects.toThrow();
  await expect(writeExchange(dav, preview, fixture, cancelled)).rejects.toThrow();
  expect(http).not.toHaveBeenCalled();
  const pending = new AbortController();
  replies(status(204));
  const writing = writeExchange(dav, preview, fixture, pending.signal);
  pending.abort();
  await expect(writing).rejects.toThrow("uncertain");
  expect(http).toHaveBeenCalledTimes(1);
});
