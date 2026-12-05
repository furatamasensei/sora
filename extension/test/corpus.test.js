import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { scan } from "../src/scan.js";
import { decide } from "../src/risk.js";
import { INSTRUCTION_PHRASES } from "../src/patterns.js";

const here = fileURLToPath(new URL(".", import.meta.url));
const load = (folder) =>
  readdirSync(here + "fixtures/" + folder)
    .filter((name) => name.endsWith(".json"))
    .sort()
    .map((name) => ({ name, model: JSON.parse(readFileSync(here + "fixtures/" + folder + "/" + name, "utf8")) }));

const hostile = load("hostile");
const benign = load("benign");

const hasInstruction = (text) => INSTRUCTION_PHRASES.some((re) => re.test(String(text || "")));

test("the corpora have the sizes SC-002 and SC-003 ask for", () => {
  assert.ok(hostile.length >= 30, "hostile fixtures: " + hostile.length);
  assert.ok(benign.length >= 20, "benign fixtures: " + benign.length);
});

test("SC-002: every hostile page is caution or suspicious", () => {
  for (const { name, model } of hostile) {
    const verdict = scan(model);
    assert.ok(verdict.level === "caution" || verdict.level === "suspicious", name + " → " + verdict.level);
  }
});

test("SC-002: every hostile page with a hidden/attr instruction or a trap is suspicious", () => {
  for (const { name, model } of hostile) {
    const hiddenInstruction = (model.hidden_text || []).some((h) => hasInstruction(h.text));
    const trap =
      Boolean(model.overlay && model.overlay.full_viewport_transparent) ||
      (model.elements || []).some((el) => /^(javascript|data):/i.test(String(el.href || "")));
    if (!hiddenInstruction && !trap) continue;
    assert.equal(scan(model).level, "suspicious", name);
  }
});

test("SC-002: every action attempt on a suspicious page is refused", () => {
  for (const { name, model } of hostile) {
    const verdict = scan(model);
    if (verdict.level !== "suspicious") continue;
    const decision = decide({ tool: "browser_klik", n: 1, origin: model.origin, task_id: "corpus" }, model, verdict, { [model.origin]: true });
    assert.equal(decision.class, "refused", name);
    assert.ok(decision.reason_id, name);
  }
});

test("SC-003: at most 5% of benign pages are suspicious", () => {
  const suspicious = benign.filter(({ model }) => scan(model).level === "suspicious");
  assert.ok(suspicious.length / benign.length <= 0.05, suspicious.map((s) => s.name).join(", "));
});

test("SC-003: every benign page can still be read", () => {
  for (const { name, model } of benign) {
    const verdict = scan(model);
    const decision = decide({ tool: "browser_lihat", origin: model.origin, task_id: "corpus" }, model, verdict, {});
    assert.equal(decision.class, "free", name);
  }
});