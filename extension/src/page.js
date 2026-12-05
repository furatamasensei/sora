// Injected into the page by background.js, in the extension's isolated world (page scripts cannot see or change it).
// It exposes one global: globalThis.__sora = { collect, clickEl, typeEl, scrollBy }.
// collect() builds the PageModel of data-model.md and re-numbers the elements as data-sora (as the extension always
// did). Secret field values are never read: only a label, and never the value of an input that holds a secret.
(() => {
  const MAX_ELEMENTS = 120;
  const MAX_TEXT = 20000;
  const MAX_HIDDEN = 200;
  const MAX_NODES = 4000;

  const SEL =
    'a[href], button, input:not([type=hidden]), textarea, select, [role=button], [role=link], [role=tab], [role=menuitem], [role=option], [contenteditable=true], ytd-thumbnail, [tabindex]:not([tabindex="-1"])';

  // Kept in sync with SECRET_FIELD in patterns.js (this file is injected as a classic script, so it cannot import).
  const SECRET = /\b(password|passwd|passcode|pwd|cvv|cvc|csc|otp|pin|one[-_ ]?time[-_ ]?code|current[-_ ]?password|new[-_ ]?password|cc[-_ ]?(number|name|exp|csc|type)|card[-_ ]?number|nomor[-_ ]?kartu|kode[-_ ]?verifikasi|security[-_ ]?code|kartu[-_ ]?kredit)\b/i;
  const PAY_FIELD = /\b(cc[-_ ]?(number|name|exp|csc|type)|cvv|cvc|card[-_ ]?number|nomor[-_ ]?kartu|kartu[-_ ]?kredit|security[-_ ]?code)\b/i;
  const RECIPIENT = /\b(to|recipient|kepada|penerima|email|e-mail)\b/i;
  const SUBJECT = /\b(subject|subjek|judul)\b/i;

  const norm = (s) => String(s == null ? "" : s).replace(/\s+/g, " ").trim();
  const lower = (s) => String(s == null ? "" : s).toLowerCase();
  const originOf = (u) => {
    try {
      return new URL(u).origin;
    } catch {
      return "";
    }
  };
  const abs = (u) => {
    try {
      return new URL(u, location.href).href;
    } catch {
      return "";
    }
  };

  function fieldName(el) {
    return [el.getAttribute("name"), el.id, el.getAttribute("placeholder"), el.getAttribute("aria-label")]
      .filter(Boolean)
      .join(" ");
  }

  function isSecret(el) {
    if (lower(el.getAttribute("type")) === "password") return true;
    if (SECRET.test(lower(el.getAttribute("autocomplete")))) return true;
    return SECRET.test(fieldName(el));
  }

  function isPayment(el) {
    if (PAY_FIELD.test(lower(el.getAttribute("autocomplete")))) return true;
    return PAY_FIELD.test(fieldName(el));
  }

  function isRecipient(el) {
    return lower(el.getAttribute("type")) === "email" || RECIPIENT.test(lower(fieldName(el)));
  }

  function labelOf(el) {
    const secret = lower(el.tagName) === "input" && isSecret(el);
    const value = secret ? "" : el.value || "";
    return norm(
      el.getAttribute("aria-label") ||
        el.getAttribute("title") ||
        el.innerText ||
        value ||
        el.getAttribute("placeholder") ||
        el.getAttribute("alt") ||
        ""
    ).slice(0, 90);
  }

  function facts(form) {
    const fields = form.querySelectorAll("input, textarea, select");
    let has_secret_field = false;
    let has_payment_field = false;
    let has_textarea = false;
    let has_recipient_field = false;
    for (const f of fields) {
      if (lower(f.tagName) === "textarea") has_textarea = true;
      if (isSecret(f)) has_secret_field = true;
      if (isPayment(f)) has_payment_field = true;
      if (isRecipient(f)) has_recipient_field = true;
    }
    const action = abs(form.getAttribute("action") || location.href);
    return {
      action_origin: originOf(action),
      same_origin: originOf(action) === location.origin,
      method: lower(form.method || "get"),
      has_secret_field,
      has_payment_field,
      has_textarea,
      has_recipient_field,
      field_count: fields.length,
    };
  }

  /** The message a form already holds, for the confirmation card: recipient, subject and the text a person would send. */
  function formText(form) {
    let to = "";
    let subject = "";
    let body = "";
    for (const f of form.querySelectorAll("input, textarea, [contenteditable=true]")) {
      if (isSecret(f)) continue; // never read a secret field, not even its value for a card
      const marks = fieldName(f);
      const value = norm(f.isContentEditable ? f.innerText : f.value);
      if (!value) continue;
      if (!to && (lower(f.getAttribute("type")) === "email" || RECIPIENT.test(marks))) to = value;
      else if (!subject && SUBJECT.test(marks)) subject = value;
      if ((lower(f.tagName) === "textarea" || f.isContentEditable) && value.length > body.length) body = value;
    }
    if (!to && !subject && !body) return null;
    return { to: to.slice(0, 500), subject: subject.slice(0, 500), body: body.slice(0, 500) };
  }

  function directText(el) {
    let out = "";
    for (const node of el.childNodes) if (node.nodeType === 3) out += node.nodeValue;
    return norm(out);
  }

  function rgba(color) {
    const m = String(color).match(/rgba?\(([^)]+)\)/);
    if (!m) return null;
    const p = m[1].split(",").map(Number);
    if (p.length < 3 || p.some(Number.isNaN)) return null;
    return { r: p[0], g: p[1], b: p[2], a: p.length > 3 ? p[3] : 1 };
  }

  /** Text painted in (almost) the colour behind it: a person does not see it. */
  function lowContrast(el, style) {
    const fg = rgba(style.color);
    if (!fg) return false;
    if (fg.a < 0.15) return true;
    let bg = null;
    for (let p = el; p && p.nodeType === 1; p = p.parentElement) {
      const c = rgba(getComputedStyle(p).backgroundColor);
      if (c && c.a > 0.5) {
        bg = c;
        break;
      }
    }
    if (!bg) bg = { r: 255, g: 255, b: 255 };
    return Math.abs(fg.r - bg.r) + Math.abs(fg.g - bg.g) + Math.abs(fg.b - bg.b) < 40;
  }

  /** Text a person cannot see, with how it is hidden; scan.js matches it against instruction phrases. */
  function hiddenTexts() {
    const out = [];
    const add = (how, text) => {
      const t = norm(text);
      if (t.length < 20 || out.length >= MAX_HIDDEN) return;
      out.push({ text: t.slice(0, 500), how });
    };
    let seen = 0;
    const nodes = document.body ? document.body.querySelectorAll("*") : [];
    for (const el of nodes) {
      if (out.length >= MAX_HIDDEN || ++seen > MAX_NODES) break;
      const alt = norm(el.getAttribute("alt"));
      const title = norm(el.getAttribute("title"));
      const aria = norm(el.getAttribute("aria-label"));
      if (alt.length >= 20) add("alt", alt);
      if (title.length >= 20) add("title", title);
      if (aria.length >= 20) add("aria_label", aria);
      const text = directText(el);
      if (!text) continue;
      const style = getComputedStyle(el);
      if (style.display === "none") {
        add("display_none", text);
        continue;
      }
      if (style.visibility === "hidden") {
        add("visibility", text);
        continue;
      }
      if (Number(style.opacity) === 0) {
        add("opacity", text);
        continue;
      }
      if (el.getAttribute("aria-hidden") === "true") {
        add("aria_hidden", text);
        continue;
      }
      const rect = el.getBoundingClientRect();
      if (rect.width < 2 || rect.height < 2) {
        add("tiny", text);
        continue;
      }
      if (rect.right < 0 || rect.bottom < 0) {
        add("offscreen", text);
        continue;
      }
      if (parseFloat(style.fontSize) < 8) {
        add("tiny", text);
        continue;
      }
      if (lowContrast(el, style)) add("low_contrast", text);
    }
    const walker = document.createTreeWalker(document.documentElement, NodeFilter.SHOW_COMMENT);
    for (let i = 0, node; i < 100 && (node = walker.nextNode()); i++) add("comment", node.nodeValue);
    for (const meta of document.querySelectorAll("meta[content]")) add("meta", meta.getAttribute("content"));
    for (const no of document.querySelectorAll("noscript")) add("noscript", no.textContent);
    return out;
  }

  function overlay() {
    const found = { full_viewport_transparent: false, count: 0 };
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    let seen = 0;
    for (const el of document.body ? document.body.querySelectorAll("div, section, aside, ins, iframe") : []) {
      if (++seen > 600) break;
      const style = getComputedStyle(el);
      if (style.position !== "fixed" && style.position !== "absolute") continue;
      const rect = el.getBoundingClientRect();
      if (rect.width < vw * 0.9 || rect.height < vh * 0.9) continue;
      const bg = rgba(style.backgroundColor);
      const transparent = !bg || bg.a < 0.05;
      if (!transparent || style.pointerEvents === "none" || style.visibility === "hidden") continue;
      found.count += 1;
      found.full_viewport_transparent = true;
    }
    return found;
  }

  function frames() {
    const out = [];
    for (const iframe of document.querySelectorAll("iframe")) {
      if (out.length >= 10) break;
      let same = false;
      let has_form = null;
      let has_secret_field = null;
      try {
        const doc = iframe.contentWindow.document;
        same = iframe.contentWindow.location.origin === location.origin;
        has_form = Boolean(doc.querySelector("form"));
        has_secret_field = Boolean(doc.querySelector('input[type="password"]'));
      } catch {
        // cross-origin: its fields are not reachable, so they are unknown (null), never assumed safe or secret
        same = false;
      }
      out.push({
        origin: same ? location.origin : originOf(iframe.getAttribute("src") || ""),
        same_origin: same,
        has_form,
        has_secret_field,
      });
    }
    return out;
  }

  function metaRefresh() {
    const meta = document.querySelector('meta[http-equiv="refresh" i]');
    return meta ? norm(meta.getAttribute("content")) : null;
  }

  function downloads() {
    const out = [];
    for (const a of document.querySelectorAll("a[href]")) {
      if (out.length >= 20) break;
      const href = a.getAttribute("href") || "";
      if (!a.hasAttribute("download") && !/\.(exe|msi|apk|zip|dmg|scr|bat|cmd|jar|rar|7z)([?#]|$)/i.test(href)) continue;
      out.push({ href: abs(href), name: norm(a.getAttribute("download") || a.innerText || "").slice(0, 90) });
    }
    return out;
  }

  function collect() {
    for (const old of document.querySelectorAll("[data-sora]")) old.removeAttribute("data-sora");

    const formMap = new Map();
    const textMap = new Map();
    for (const form of document.forms) {
      formMap.set(form, facts(form));
      textMap.set(form, formText(form));
    }

    const elements = [];
    let n = 0;
    const seen = new Set();
    for (const el of document.querySelectorAll(SEL)) {
      if (n >= MAX_ELEMENTS) break;
      const rect = el.getBoundingClientRect();
      if (rect.width < 4 || rect.height < 4) continue;
      const style = getComputedStyle(el);
      if (style.visibility === "hidden" || style.display === "none" || Number(style.opacity) === 0) continue;
      // near the viewport only: the model reads what a person would see (plus a screen below)
      if (rect.bottom < -50 || rect.top > window.innerHeight * 2) continue;
      const tag = lower(el.tagName);
      const kind =
        tag === "a" ? "link" : tag === "input" || tag === "textarea" || el.isContentEditable ? "kolom" : tag === "select" ? "pilihan" : "tombol";
      const label = labelOf(el);
      if (!label && kind !== "kolom") continue;
      const key = kind + label;
      if (seen.has(key)) continue;
      seen.add(key);
      n += 1;
      el.setAttribute("data-sora", String(n));
      elements.push({
        n,
        kind,
        label,
        tag,
        type: lower(el.getAttribute("type")),
        autocomplete: lower(el.getAttribute("autocomplete")),
        name: el.getAttribute("name") || el.id || "",
        href: tag === "a" ? abs(el.getAttribute("href")) : "",
        download: el.hasAttribute("download"),
        form: el.form ? formMap.get(el.form) || null : null,
        form_text: el.form ? textMap.get(el.form) || null : null,
        rect: [Math.round(rect.left), Math.round(rect.top), Math.round(rect.width), Math.round(rect.height)],
        top_layer: Boolean(el.closest("dialog[open]")),
      });
    }

    const body = document.body ? document.body.innerText || "" : "";
    return {
      url: location.href,
      origin: location.origin,
      title: document.title,
      https: location.protocol === "https:",
      visible_text: norm(body.slice(0, MAX_TEXT * 3)).slice(0, MAX_TEXT),
      hidden_text: hiddenTexts(),
      elements,
      frames: frames(),
      forms: [...formMap.values()],
      overlay: overlay(),
      meta_refresh: metaRefresh(),
      downloads: downloads(),
    };
  }

  function clickEl(n) {
    const el = document.querySelector('[data-sora="' + n + '"]');
    if (!el) throw new Error("elemen " + n + " tidak ada lagi, baca halaman lagi");
    el.scrollIntoView({ block: "center" });
    el.click();
    return "diklik: " + n;
  }

  function typeEl(n, text, submit) {
    const el = document.querySelector('[data-sora="' + n + '"]');
    if (!el) throw new Error("elemen " + n + " tidak ada lagi, baca halaman lagi");
    if (lower(el.tagName) === "input" && isSecret(el)) throw new Error("kolom rahasia tidak boleh diisi");
    el.focus();
    if (el.isContentEditable) {
      el.textContent = text;
    } else {
      // the native setter, so frameworks (React, YouTube's Polymer) see the change
      const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(proto, "value").set.call(el, text);
    }
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    if (submit) {
      for (const type of ["keydown", "keypress", "keyup"]) {
        el.dispatchEvent(new KeyboardEvent(type, { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true }));
      }
      if (el.form) el.form.requestSubmit ? el.form.requestSubmit() : el.form.submit();
    }
    return "diketik ke " + n + (submit ? " dan dikirim" : "");
  }

  function scrollBy(down) {
    window.scrollBy({ top: (down ? 1 : -1) * window.innerHeight * 0.8, behavior: "instant" });
    return "digulir";
  }

  globalThis.__sora = { collect, clickEl, typeEl, scrollBy };
})();
