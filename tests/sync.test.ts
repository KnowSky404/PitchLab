import { test, expect, spyOn } from "bun:test";
import { endpoint, transfer, type Backup } from "../src/storage/sync";
import { defaults } from "../src/storage/schema";
const dav = {
  kind: "dav",
  url: "https://example.org/pitchlab.json",
  user: "test",
  password: "synthetic",
} as const;
const gist = { kind: "gist", id: "abcde", token: "synthetic" } as const;
const snapshot: Backup = { syncVersion: 1, schemaVersion: 1, sessions: [], settings: defaults };
const signal = new AbortController().signal;
test("reject unsafe URLs and non-ID Gist inputs", () => {
  for (const url of [
    "http://example.org/pitchlab.json",
    "https://me@example.org/pitchlab.json",
    "https://example.org/path#fragment",
    "https://example.org/pitchlab.json?token=x",
  ])
    expect(() => endpoint({ ...dav, url })).toThrow();
  expect(() => endpoint({ ...gist, id: "../other" })).toThrow();
});
test("fail closed for oversized, public, truncated, stale and unverified writes", async () => {
  const fetchMock = spyOn(globalThis, "fetch");
  try {
    const data = JSON.stringify(snapshot);
    for (const flags of [
      { public: true, truncated: false },
      { public: false, truncated: true },
    ]) {
      fetchMock.mockResolvedValueOnce(
        Response.json({
          id: gist.id,
          public: flags.public,
          files: { "pitchlab.json": { truncated: flags.truncated, content: data } },
        }),
      );
      await expect(transfer(gist, snapshot, "pull", signal, () => true)).rejects.toThrow("invalid");
    }
    fetchMock.mockResolvedValueOnce(new Response("a".repeat(950001)));
    await expect(transfer(dav, snapshot, "pull", signal, () => true)).rejects.toThrow("size");
    fetchMock.mockResolvedValueOnce(new Response(data));
    await expect(transfer(dav, snapshot, "push", signal, () => true)).rejects.toThrow("etag");
    fetchMock
      .mockResolvedValueOnce(new Response(data, { headers: { etag: '"old"' } }))
      .mockResolvedValueOnce(new Response(null, { status: 412 }));
    await expect(transfer(dav, snapshot, "push", signal, () => true)).rejects.toThrow("412");
    fetchMock
      .mockResolvedValueOnce(new Response(null, { status: 404 }))
      .mockResolvedValueOnce(new Response(null, { status: 202 }))
      .mockResolvedValueOnce(new Response(null, { status: 404 }));
    await expect(transfer(dav, snapshot, "push", signal, () => true)).rejects.toThrow("verify");
  } finally {
    fetchMock.mockRestore();
  }
});

test("directory URLs and legacy file URLs converge, custom files remain explicit", () => {
  for (const url of [
    "https://example.org/path",
    "https://example.org/path/",
    "https://example.org/path/pitchlab.json",
  ]) {
    expect(endpoint({ ...dav, url })).toBe("https://example.org/path/pitchlab.json");
  }
  const custom = "https://example.org/home/My%20backup.json";
  expect(endpoint({ ...dav, url: custom })).toBe(custom);
  expect(() => endpoint({ ...gist, name: "../bad.json" })).toThrow("filename");
});
const auto = { ...gist, id: "" };
const entry = { id: gist.id, public: false, files: { "pitchlab.json": {} } };
test("find a secret Gist on a later page without following arbitrary links", async () => {
  const mock = spyOn(globalThis, "fetch");
  try {
    mock
      .mockResolvedValueOnce(
        Response.json([{ ...entry, public: true }], {
          headers: { Link: '<https://example.org/steal>; rel="next"' },
        }),
      )
      .mockResolvedValueOnce(Response.json([entry]))
      .mockResolvedValueOnce(
        Response.json({
          ...entry,
          files: { "pitchlab.json": { content: JSON.stringify(snapshot) } },
        }),
      );
    const result = await transfer(auto, snapshot, "pull", signal, () => true);
    expect(result?.backup).toEqual(snapshot);
    expect(mock.mock.calls.map((call) => call[0])).toEqual([
      "https://api.github.com/gists?page=1",
      "https://api.github.com/gists?page=2",
      "https://api.github.com/gists/abcde",
    ]);
  } finally {
    mock.mockRestore();
  }
});
test("missing, ambiguous, failed and changing listings never cause blind writes", async () => {
  const mock = spyOn(globalThis, "fetch");
  try {
    mock.mockResolvedValueOnce(Response.json([]));
    await expect(transfer(auto, snapshot, "pull", signal, () => true)).rejects.toThrow("missing");
    mock.mockResolvedValueOnce(Response.json([entry, { ...entry, id: "98765" }]));
    await expect(transfer(auto, snapshot, "push", signal, () => true)).rejects.toThrow("multiple");
    mock.mockResolvedValueOnce(new Response(null, { status: 403 }));
    await expect(transfer(auto, snapshot, "push", signal, () => true)).rejects.toThrow("403");
    mock.mockResolvedValueOnce(Response.json([])).mockResolvedValueOnce(Response.json([entry]));
    await expect(transfer(auto, snapshot, "push", signal, () => true)).rejects.toThrow("conflict");
    expect(mock.mock.calls.every((c) => c[1]?.method === "GET")).toBe(true);
  } finally {
    mock.mockRestore();
  }
});
test("custom Gist file is created secret and discoverable by name", async () => {
  const mock = spyOn(globalThis, "fetch");
  try {
    const name = "耳训.json";
    const files = { [name]: { content: JSON.stringify(snapshot) } };
    const result = { ...entry, files };
    mock
      .mockResolvedValueOnce(Response.json([entry]))
      .mockResolvedValueOnce(Response.json([entry]))
      .mockResolvedValueOnce(Response.json(result));
    await transfer({ ...auto, name }, snapshot, "push", signal, () => true);
    expect(JSON.parse(String(mock.mock.calls[2][1]?.body))).toMatchObject({ public: false, files });
    mock
      .mockResolvedValueOnce(Response.json([result]))
      .mockResolvedValueOnce(Response.json(result));
    expect(
      (await transfer({ ...auto, name }, snapshot, "pull", signal, () => true))?.backup,
    ).toEqual(snapshot);
  } finally {
    mock.mockRestore();
  }
});
