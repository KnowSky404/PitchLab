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
    "https://example.org/path",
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
