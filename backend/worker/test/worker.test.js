import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { createHandler } from "../src/index.js";

const invite = "test-invite-token";
const inviteHash = createHash("sha256").update(invite).digest("hex");
function token() {
  return invite;
}
class MemoryKV {
  values = new Map();
  async get(key, type) {
    const value = this.values.get(key) ?? null;
    if (type === "arrayBuffer" && value instanceof Uint8Array) return value.buffer.slice(value.byteOffset, value.byteOffset + value.byteLength);
    return value;
  }
  async put(key, value) { this.values.set(key, value instanceof Uint8Array ? value : String(value)); }
}
const env = {
  OPENAI_API_KEY: "upstream-test-key",
  INVITE_TOKEN_HASHES: inviteHash,
  DAILY_REQUEST_CAP: "5",
  DAILY_SPEND_CAP_USD: "1",
  AK14_USAGE: new MemoryKV(),
  AK14_ASSETS: new MemoryKV(),
};
function body() {
  return {
    model: "gpt-6-luna", store: false, max_output_tokens: 16000,
    reasoning: { effort: "low" },
    text: { format: { type: "json_schema", name: "triage", strict: true, schema: { type: "object" } } },
    input: [{ role: "system", content: "System" },
      { role: "user", content: [{ type: "input_text", text: "Photo" },
        { type: "input_image", image_url: "data:image/jpeg;base64,AA==", detail: "high" }] }],
  };
}
function request(value = body(), auth = token()) {
  return new Request("https://ak14.example/v1/responses", { method: "POST",
    headers: { authorization: `Bearer ${auth}`, "content-type": "application/json" },
    body: JSON.stringify(value) });
}

test("forwards bounded triage and judge schemas and returns provider response", async () => {
  let seen;
  const handler = createHandler(async (url, options) => {
    seen = { url, options };
    return Response.json({ status: "completed", output: [], usage: { input_tokens: 100, input_tokens_details: { cached_tokens: 20 }, output_tokens: 10 } });
  });
  const response = await handler(request(), env);
  assert.equal(response.status, 200);
  assert.equal(seen.url, "https://api.openai.com/v1/responses");
  assert.equal(seen.options.headers.authorization, "Bearer upstream-test-key");
  assert.equal(JSON.parse(seen.options.body).store, false);
  assert.equal((await response.json()).status, "completed");
  const judge = body(); judge.text.format.name = "judge";
  assert.equal((await handler(request(judge), env)).status, 200);
  assert.ok(env.AK14_USAGE.values.has(`${inviteHash}:${new Date().toISOString().slice(0, 10)}:requests`));
});

test("allows the bounded occasion split schema", async () => {
  const occasion = body();
  occasion.text.format.name = "occasion_split";
  const response = await createHandler(async () => Response.json({ status: "completed", output: [], usage: {} }))(
    request(occasion), env);
  assert.equal(response.status, 200);
});

test("rejects unsigned requests, unsupported model calls, and rate limit", async () => {
  const handler = createHandler(async () => { throw new Error("must not forward"); });
  assert.equal((await handler(request(body(), "bad-token"), env)).status, 401);
  const altered = body(); altered.model = "gpt-6-astra";
  assert.equal((await handler(request(altered), env)).status, 400);
  const stored = body(); stored.store = true;
  assert.equal((await handler(request(stored), env)).status, 400);
  const cappedEnv = { ...env, AK14_USAGE: new MemoryKV(), DAILY_REQUEST_CAP: "1" };
  await handler(request(), cappedEnv);
  const capped = await handler(request(), cappedEnv);
  assert.equal(capped.status, 429);
  assert.equal((await capped.json()).limit, "daily_requests");
});

test("authenticates by configured SHA-256 token hash and denies unknown tokens", async () => {
  const handler = createHandler(async () => Response.json({ usage: {} }));
  assert.equal((await handler(request(body(), "not-the-invite"), env)).status, 401);
  assert.equal((await handler(request(), { ...env, INVITE_TOKEN_HASHES: "" })).status, 401);
});

test("rejects requests after the per-token daily spend cap is reached", async () => {
  const kv = new MemoryKV();
  const date = new Date().toISOString().slice(0, 10);
  await kv.put(`${inviteHash}:${date}:spend`, "0.25");
  const response = await createHandler(async () => { throw new Error("must not forward"); })(request(), {
    ...env, AK14_USAGE: kv, DAILY_SPEND_CAP_USD: "0.25",
  });
  assert.equal(response.status, 429);
  assert.equal((await response.json()).limit, "daily_spend");
});

test("rejects a streamed body over the limit before parsing or forwarding it", async () => {
  const handler = createHandler(async () => { throw new Error("must not forward"); });
  const chunk = new Uint8Array(2 * 1024 * 1024);
  const stream = new ReadableStream({
    start(controller) {
      for (let i = 0; i < 4; i++) controller.enqueue(chunk);
      controller.enqueue(new Uint8Array([0]));
      controller.close();
    },
  });
  const oversized = new Request("https://ak14.example/v1/responses", {
    method: "POST", headers: { authorization: `Bearer ${token()}` }, body: stream, duplex: "half",
  });
  const response = await handler(oversized, env);
  assert.equal(response.status, 413);
});

test("serves a versioned style config matching the bundled style pack", async () => {
  const handler = createHandler();
  const response = await handler(new Request("https://ak14.example/v1/config"), env);
  assert.equal(response.status, 200);
  const config = await response.json();
  const bundled = JSON.parse(await readFile(new URL("../../../Sources/Render/Resources/StylePacks/starter-editorial.json", import.meta.url)));
  assert.deepEqual(config.stylePacks[0], bundled);
  assert.equal(typeof config.stylePacks[0].constitution, "string");
  assert.deepEqual(config.stylePacks[0].referenceImages, []);
  assert.deepEqual(config.stylePacks[0].trendNotes, []);
  assert.deepEqual(config.stylePacks[0].judge, { enabled: false, candidates: 6 });
});

test("config ETag carries a content revision and schema version 1", async () => {
  const handle = createHandler(async () => { throw new Error("no upstream"); });
  const res = await handle(new Request("https://x/v1/config"), {});
  const etag = res.headers.get("etag");
  assert.match(etag, /^"starter-editorial-1\.0\.0-config-1-[0-9a-f]{8}"$/);
  const body = await res.json();
  assert.equal(body.configVersion, 1);
  assert.ok(!JSON.stringify(body).includes("Avoid recognizable template fingerprints"));
  const again = await handle(new Request("https://x/v1/config", { headers: { "if-none-match": etag } }), {});
  assert.equal(again.status, 304);
  assert.equal(again.headers.get("etag"), etag);
  assert.equal(await again.text(), "");
  const stale = await handle(new Request("https://x/v1/config", {
    headers: { "if-none-match": '"starter-editorial-1.0.0-config-1"' },
  }), {});
  assert.equal(stale.status, 200);
  assert.deepEqual(await stale.json(), body);
});

test("serves hash-addressed reference assets and rejects missing or corrupt bytes", async () => {
  const bytes = new TextEncoder().encode("jpeg bytes");
  const hash = createHash("sha256").update(bytes).digest("hex");
  const assets = new MemoryKV();
  await assets.put(hash, bytes);
  const handler = createHandler();
  const response = await handler(new Request(`https://ak14.example/v1/assets/${hash}`), { AK14_ASSETS: assets });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("content-type"), "image/jpeg");
  assert.match(response.headers.get("cache-control"), /immutable/);
  assert.deepEqual(new Uint8Array(await response.arrayBuffer()), bytes);
  assert.equal((await handler(new Request(`https://ak14.example/v1/assets/${"0".repeat(64)}`), { AK14_ASSETS: assets })).status, 404);
  const corrupt = new MemoryKV();
  await corrupt.put(hash, new TextEncoder().encode("other bytes"));
  assert.equal((await handler(new Request(`https://ak14.example/v1/assets/${hash}`), { AK14_ASSETS: corrupt })).status, 500);
});

test("serves bundled themes, prefers a sound published copy and ignores a broken one", async () => {
  const handler = createHandler();
  const request = headers => new Request("https://ak14.example/v1/themes", { headers });
  const withKV = value => ({ AK14_ASSETS: { get: async key => key === "themes:v1" ? value : null } });
  const bundled = JSON.parse(await readFile(new URL("../src/themes.json", import.meta.url), "utf8"));
  const first = await handler(request(), {});
  assert.equal(first.status, 200);
  assert.deepEqual(await first.json(), bundled);
  const again = await handler(request({ "if-none-match": first.headers.get("etag") }), {});
  assert.equal(again.status, 304);
  const published = JSON.stringify({ version: 1, pages: {}, themes: [{ id: "new" }] });
  const live = await handler(request(), withKV(published));
  assert.equal(await live.text(), published);
  assert.notEqual(live.headers.get("etag"), first.headers.get("etag"));
  for (const broken of ["<html>", "{}", JSON.stringify({ version: 1, themes: [] })]) assert.deepEqual(await (await handler(request(), withKV(broken))).json(), bundled);
});
