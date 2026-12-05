import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

// The manifests are written by extension/tools/pack.ps1; skip until someone has packed them.
const dist = fileURLToPath(new URL("../dist/", import.meta.url));
const read = (browser) => JSON.parse(readFileSync(dist + browser + "/manifest.json", "utf8"));
const chromiumPath = dist + "chromium/manifest.json";
const firefoxPath = dist + "firefox/manifest.json";

test("the Chromium build is MV3 with a service worker and no Firefox keys", { skip: !existsSync(chromiumPath) }, () => {
  const m = read("chromium");
  assert.equal(m.manifest_version, 3);
  assert.equal(m.background.service_worker, "src/background.js");
  assert.equal(m.background.scripts, undefined);
  assert.equal(m.sidebar_action, undefined);
  assert.equal(m.browser_specific_settings, undefined);
  assert.ok(m.side_panel && m.side_panel.default_path, "side_panel.default_path");
  assert.ok((m.permissions || []).includes("sidePanel"));
});

test("the Firefox build is MV3 with scripts, gecko and a sidebar but no side panel", { skip: !existsSync(firefoxPath) }, () => {
  const m = read("firefox");
  assert.equal(m.manifest_version, 3);
  assert.ok((m.background.scripts || []).includes("src/background.js"));
  assert.equal(m.background.service_worker, undefined);
  assert.ok(m.browser_specific_settings && m.browser_specific_settings.gecko.id);
  assert.ok(m.sidebar_action && m.sidebar_action.default_panel);
  assert.equal(m.side_panel, undefined);
  assert.ok(!(m.permissions || []).includes("sidePanel"));
});