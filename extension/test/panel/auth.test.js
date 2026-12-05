// Sign-in wire: the QR code pair, the poll states, and the session kept in storage.local.
// Run with: node --test extension/test/
import test from "node:test";
import assert from "node:assert/strict";

// The module reads chrome.storage at call time, so a small fake is enough.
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

const { startSignIn, pollSignIn, token, signOut, SESSION_KEY, QR_PREFIX, SERVER } = await import("../../src/auth.js");

const calls = [];
function respond(status, body) {
  globalThis.fetch = async (url, init = {}) => {
    calls.push({ url, init, body: init.body });
    return { ok: status >= 200 && status < 300, status, json: async () => body };
  };
}

test.beforeEach(() => {
  for (const key of Object.keys(store)) delete store[key];
  calls.length = 0;
});

test("startSignIn posts for a code and reports its own expiry", async () => {
  respond(200, { code: "kode", secret: "rahasia", expires_in: 120 });
  const before = Math.floor(Date.now() / 1000);
  const started = await startSignIn();
  assert.equal(started.code, "kode");
  assert.equal(started.secret, "rahasia");
  assert.ok(started.expires_at >= before + 119 && started.expires_at <= before + 121);
  assert.equal(calls[0].url, SERVER + "/auth/qr");
  assert.equal(calls[0].init.method, "POST");
});

test("startSignIn refuses a reply without a code", async () => {
  respond(200, {});
  await assert.rejects(() => startSignIn());
});

test("the QR carries the prefix the phone's scanner knows", () => {
  assert.equal(QR_PREFIX + "abc", "sorarin-login:abc");
});

test("a poll still waiting is null", async () => {
  respond(202, null);
  assert.equal(await pollSignIn({ code: "kode", secret: "rahasia" }), null);
  assert.equal(calls[0].url, SERVER + "/auth/qr/kode");
  assert.equal(calls[0].init.headers["x-qr-secret"], "rahasia");
});

test("a poll past its expiry says so", async () => {
  respond(410, null);
  assert.equal(await pollSignIn({ code: "kode", secret: "rahasia" }), "expired");
});

test("an approved poll saves the session and returns the token", async () => {
  respond(200, { token: "sesi-1", account: "seseorang" });
  const answer = await pollSignIn({ code: "kode", secret: "rahasia" });
  assert.deepEqual(answer, { token: "sesi-1" });
  assert.equal(store[SESSION_KEY].token, "sesi-1");
  assert.equal(typeof store[SESSION_KEY].signed_in_at, "number");
});

test("a refused poll throws and saves nothing", async () => {
  respond(401, { error: "invalid_qr_secret" });
  await assert.rejects(() => pollSignIn({ code: "kode", secret: "salah" }));
  assert.equal(store[SESSION_KEY], undefined);
});

test("token reads the saved session and signOut removes it", async () => {
  assert.equal(await token(), null);
  store[SESSION_KEY] = { token: "sesi-1", signed_in_at: 1 };
  assert.equal(await token(), "sesi-1");
  await signOut();
  assert.equal(await token(), null);
});
