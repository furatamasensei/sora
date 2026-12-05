import { test } from "node:test";
import assert from "node:assert/strict";
import { isPanelSender } from "../src/sender.js";

// The panel of this extension, as the background worker sees a real message from it.
const id = "abcdefghijklmnopabcdefghijklmnop";
const panelUrl = "chrome-extension://" + id + "/panel/panel.html";
const who = (sender) => isPanelSender(sender, { id, panelUrl });

test("the panel document of this extension is accepted", () => {
  assert.equal(who({ id, url: panelUrl }), true);
  assert.equal(who({ id, url: panelUrl + "#card" }), true);
});

test("the same path on a web origin is refused", () => {
  assert.equal(who({ id, url: "https://evil.example/panel/panel.html" }), false);
  assert.equal(who({ id, url: "https://evil.example/panel/panel.html?x=1" }), false);
});

test("another extension id is refused", () => {
  assert.equal(who({ id: "ponmlkjihgfedcbaponmlkjihgfedcba", url: panelUrl }), false);
  assert.equal(who({ id: undefined, url: panelUrl }), false);
});

test("a sender that carries a tab (a content script) is refused", () => {
  assert.equal(who({ id, url: panelUrl, tab: { id: 3 } }), false);
});

test("a missing url is refused", () => {
  assert.equal(who({ id }), false);
  assert.equal(who({ id, url: "" }), false);
  assert.equal(who(undefined), false);
});

test("another page of this extension is refused", () => {
  assert.equal(who({ id, url: "chrome-extension://" + id + "/options/options.html" }), false);
});
