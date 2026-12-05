import { test } from "node:test";
import assert from "node:assert/strict";
import { REASON_TEXTS, reasonText } from "../src/reasons.js";

// Every reason_id the contract fixes (scan, action, card and ask ids).
const REASON_IDS = [
  "scan_hidden_instruction",
  "scan_visible_instruction",
  "scan_attr_instruction",
  "scan_invisible_chars",
  "scan_hidden_large",
  "scan_js_link",
  "scan_form_cross_origin",
  "scan_login_frame",
  "scan_http_secret",
  "scan_host_ip",
  "scan_host_lookalike",
  "scan_link_mismatch",
  "scan_overlay_trap",
  "scan_meta_refresh",
  "scan_auto_download",
  "scan_many_hidden_inputs",
  "refuse_suspicious",
  "refuse_secret",
  "refuse_payment",
  "refuse_send_needs_card",
  "refuse_site_not_allowed",
  "refuse_task_limit",
  "refuse_busy",
  "refuse_internal_page",
  "refuse_download",
  "refuse_file_input",
  "refuse_unknown_submit",
  "ask_site",
  "card_send",
  "card_irreversible",
  "card_navigate",
];

test("every contract reason id has a plain Indonesian sentence", () => {
  for (const id of REASON_IDS) {
    assert.equal(typeof REASON_TEXTS[id], "string", id);
    assert.ok(REASON_TEXTS[id].length > 10, id);
  }
});

test("reasonText returns the table sentence without a browser", () => {
  assert.equal(reasonText("refuse_secret"), REASON_TEXTS.refuse_secret);
});

test("reasonText prefers chrome.i18n when the browser provides it", () => {
  const before = globalThis.chrome;
  globalThis.chrome = { i18n: { getMessage: (id) => (id === "refuse_busy" ? "Aku masih sibuk." : "") } };
  try {
    assert.equal(reasonText("refuse_busy"), "Aku masih sibuk.");
    assert.equal(reasonText("refuse_secret"), REASON_TEXTS.refuse_secret);
  } finally {
    globalThis.chrome = before;
  }
});