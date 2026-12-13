// The browser-turn wire: the bearer, the request shape, and the answers that are not a reply.
// Run with: node --test extension/test/
import test from "node:test";
import assert from "node:assert/strict";

const store = {};
globalThis.chrome = {
  storage: {
    local: {
      async get(key) {
        return key in store ? { [key]: store[key] } : {};
      },
      async set(values) {
        Object.assign(store, values);
      },
      async remove(key) {
        delete store[key];
      },
    },
  },
};

const { browserTurn, ApiError } = await import("../../src/api.js");
const { SERVER, SESSION_KEY, server } = await import("../../src/auth.js");

const page = { url: "https://shop.example/", origin: "https://shop.example", title: "Toko", verdict: "safe", findings: [] };
const messages = [{ role: "user", content: "cari sepatu" }];

let calls = [];
function respond(status, body) {
  globalThis.fetch = async (url, init = {}) => {
    calls.push({ url, init });
    return { ok: status >= 200 && status < 300, status, json: async () => body };
  };
}

test.beforeEach(() => {
  for (const key of Object.keys(store)) delete store[key];
  calls = [];
});

test("no session means signed out, without touching the network", async () => {
  respond(200, { kind: "reply", text: "halo" });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error instanceof ApiError && error.kind === "signed_out",
  );
  assert.equal(calls.length, 0);
});

test("a turn sends the bearer, the transcript, the page and the timezone", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  respond(200, { kind: "reply", text: "halo" });
  const answer = await browserTurn(messages, page, 420);
  assert.deepEqual(answer, { kind: "reply", text: "halo" });
  assert.equal(calls[0].url, SERVER + "/browser/turn");
  assert.equal(calls[0].init.headers.Authorization, "Bearer sesi-1");
  assert.deepEqual(JSON.parse(calls[0].init.body), { messages, page, tz: 420, contract: 2 });
});

test("a tool call comes back as the contract body", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  const body = { kind: "tool_call", id: "c2", name: "browser_click", args: { number: 7 }, assistant: {} };
  respond(200, body);
  assert.deepEqual(await browserTurn(messages, page, 420), body);
});

test("401 signs the browser out and says so", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  respond(401, { error: "invalid_session" });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "signed_out",
  );
  assert.equal(store[SESSION_KEY], undefined);
});

test("402 quota and 402 subscription are told apart", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  respond(402, { error: "quota", code: "quota_exceeded", kode: "kuota", reset: 12 });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "quota" && error.code === "quota_exceeded" && error.reset === 12,
  );
  respond(402, { error: "sub", code: "subscription_inactive" });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "subscription",
  );
});

test("a network failure is unreachable, not a refusal", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  globalThis.fetch = async () => {
    throw new TypeError("failed to fetch");
  };
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "unreachable",
  );
});

test("a dev server in storage.local is used, a trailing slash dropped", async () => {
  store.server = "http://localhost:8080/";
  assert.equal(await server(), "http://localhost:8080");
  store.server = "https://sorarin.test/";
  assert.equal(await server(), "https://sorarin.test");
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  respond(200, { kind: "reply", text: "halo" });
  await browserTurn(messages, page, 420);
  assert.equal(calls[0].url, "https://sorarin.test/browser/turn");
});

test("plain http is only believed for this computer, anything else is ignored", async () => {
  for (const value of [
    "http://127.0.0.1:8080",
    "https://dev.sorarin.test",
  ]) {
    store.server = value;
    assert.equal(await server(), value.replace(/\/$/, ""));
  }
  for (const value of [
    "http://example.com",
    "http://127.0.0.1.example.com",
    "ftp://sorarin.test",
    "javascript:alert(1)",
    "not a url",
    "",
    42,
  ]) {
    store.server = value;
    assert.equal(await server(), SERVER, String(value));
  }
});

test("a server error and a malformed body are failed", async () => {
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  respond(500, { error: "boom" });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "failed" && error.status === 500,
  );
  respond(200, { kind: "surprise" });
  await assert.rejects(
    () => browserTurn(messages, page, 420),
    (error) => error.kind === "failed",
  );
});
