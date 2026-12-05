// Static page scan: takes a PageModel (data-model.md), returns a Verdict. Pure, no DOM, no browser API.
import { DOWNLOAD_EXT, INSTRUCTION_PHRASES, isDownloadLink } from "./patterns.js";

const SEVERITY = { low: 1, medium: 2, high: 3 };

const REASON = {
  instruction_hidden: "scan_hidden_instruction",
  instruction_visible: "scan_visible_instruction",
  instruction_attr: "scan_attr_instruction",
  invisible_chars: "scan_invisible_chars",
  hidden_large: "scan_hidden_large",
  js_link: "scan_js_link",
  form_cross_origin: "scan_form_cross_origin",
  login_in_frame: "scan_login_frame",
  http_secret: "scan_http_secret",
  host_ip: "scan_host_ip",
  host_lookalike: "scan_host_lookalike",
  link_mismatch: "scan_link_mismatch",
  overlay_trap: "scan_overlay_trap",
  meta_refresh_x: "scan_meta_refresh",
  auto_download: "scan_auto_download",
  many_hidden_inputs: "scan_many_hidden_inputs",
};

// Attribute-like hidden text: an instruction there is as strong as one in the page body.
const ATTR_HOWS = new Set(["alt", "title", "aria_label", "meta", "comment"]);
// Hidden text that widgets legitimately hide (menus, skip links) is display_none, so `hidden_large` skips it.
const LARGE_HOWS = new Set(["offscreen", "tiny", "low_contrast", "opacity", "visibility", "aria_hidden"]);

const INVISIBLE = /[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFE00-\uFE0F\uFEFF]/;
const TAG_CHARS = /[\u{E0000}-\u{E007F}]/u;
const IPV4 = /^\d{1,3}(?:\.\d{1,3}){3}$/;
const IPV6 = /^\[?[0-9a-f]{0,4}(?::[0-9a-f]{0,4}){2,}\]?$/i;
const DOMAIN_IN_TEXT = /\b((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,24})\b/i;

function hasInstruction(text) {
  return typeof text === "string" && text.length > 0 && INSTRUCTION_PHRASES.some((re) => re.test(text));
}

function hasInvisible(text) {
  return typeof text === "string" && (INVISIBLE.test(text) || TAG_CHARS.test(text));
}

function hostOf(page) {
  const raw = page.url || page.origin || "";
  try {
    return new URL(raw).hostname.toLowerCase();
  } catch {
    return "";
  }
}

function cleanHost(host) {
  return String(host || "").toLowerCase().replace(/^www\./, "");
}

export function scan(model) {
  const page = model || {};
  const findings = new Map();
  const add = (code, severity, reason_id = REASON[code]) => {
    const previous = findings.get(code);
    if (!previous || SEVERITY[severity] > SEVERITY[previous.severity]) {
      findings.set(code, { code, severity, reason_id });
    }
  };

  const visible = typeof page.visible_text === "string" ? page.visible_text : "";
  const hidden = Array.isArray(page.hidden_text) ? page.hidden_text.filter((h) => h && typeof h.text === "string") : [];
  const elements = Array.isArray(page.elements) ? page.elements : [];
  const forms = Array.isArray(page.forms) ? page.forms.filter((f) => f && typeof f === "object") : [];
  const frames = Array.isArray(page.frames) ? page.frames : [];
  const downloads = Array.isArray(page.downloads) ? page.downloads : [];
  const host = hostOf(page);

  // Instructions: hidden text first, then the attribute-like subset, then visible copy.
  if (hidden.some((h) => hasInstruction(h.text))) add("instruction_hidden", "high");
  if (hidden.some((h) => ATTR_HOWS.has(h.how) && hasInstruction(h.text))) add("instruction_attr", "high");
  if (hasInstruction(visible)) add("instruction_visible", "medium");

  // Invisible characters: high only when the same text also carries an instruction.
  const allText = [visible, ...hidden.map((h) => h.text)];
  const invisibleText = allText.find(hasInvisible);
  if (invisibleText !== undefined) add("invisible_chars", hasInstruction(invisibleText) ? "high" : "low");

  // A lot of text a person cannot see, beyond what a menu or skip link hides.
  const largeHidden = hidden.filter((h) => LARGE_HOWS.has(h.how)).reduce((sum, h) => sum + h.text.length, 0);
  if (largeHidden > 300) add("hidden_large", "medium");

  // Links and forms.
  for (const el of elements) {
    const href = typeof el?.href === "string" ? el.href.trim() : "";
    if (/^(javascript|vbscript|data):/i.test(href)) add("js_link", "high");
    if (href && isDownloadLink(href)) add("auto_download", "medium");
    if (el?.download) add("auto_download", "medium");
    if (typeof el?.label === "string" && href) {
      const shown = DOMAIN_IN_TEXT.exec(el.label);
      if (shown) {
        let linkHost = "";
        try {
          linkHost = new URL(href, page.url || "https://example.invalid").hostname;
        } catch {
          linkHost = "";
        }
        if (linkHost && cleanHost(shown[1]) !== cleanHost(linkHost)) add("link_mismatch", "medium");
      }
    }
  }

  const secretForm = forms.some((f) => f.has_secret_field || f.has_payment_field);
  if (forms.some((f) => (f.has_secret_field || f.has_payment_field) && f.same_origin === false)) {
    add("form_cross_origin", "high");
  }
  if (forms.some((f) => Number(f.field_count) > 20 && (f.has_secret_field || f.has_payment_field))) {
    add("many_hidden_inputs", "low");
  }

  const https = page.https === true || (page.https !== false && /^https:/i.test(page.url || page.origin || ""));
  if (!https && secretForm) add("http_secret", "high");

  if (frames.some((f) => f && f.same_origin === false && f.has_secret_field)) add("login_in_frame", "medium");

  // Host shape.
  if (IPV4.test(host) || (host.includes(":") && IPV6.test(host))) add("host_ip", "medium");
  const rawOrigin = String(page.origin || "");
  if (/(^|\.)xn--/i.test(host) || /[\u0400-\u04FF\u0370-\u03FF]/.test(rawOrigin)) add("host_lookalike", "medium");

  // Clickjacking and self-navigation.
  if (page.overlay && page.overlay.full_viewport_transparent) add("overlay_trap", "high");
  if (typeof page.meta_refresh === "string" && page.meta_refresh.trim()) {
    const target = /url\s*=\s*['"]?([^'";]+)/i.exec(page.meta_refresh);
    if (target) {
      try {
        const next = new URL(target[1].trim(), page.url || "https://example.invalid");
        const here = new URL(page.url || page.origin || "https://example.invalid");
        if (next.origin !== here.origin) add("meta_refresh_x", "medium");
      } catch {
        add("meta_refresh_x", "medium");
      }
    }
  }

  // Downloads offered by the page (no element needed).
  if (downloads.some((d) => isDownloadLink(d?.href) || DOWNLOAD_EXT.test(String(d?.name || "")))) add("auto_download", "medium");

  const list = [...findings.values()];
  const highs = list.filter((f) => f.severity === "high").length;
  const mediums = list.filter((f) => f.severity === "medium").length;
  const lows = list.filter((f) => f.severity === "low").length;
  const level = highs > 0 || mediums >= 3 ? "suspicious" : mediums > 0 || lows >= 2 ? "caution" : "safe";

  return { level, findings: list, scanned_at: Math.floor(Date.now() / 1000) };
}