// Action gate: classifies one browser action from DOM facts (never from what the model says).
// Pure, no DOM, no browser API: background.js passes PageModel, Verdict and the site grants.
import {
  IRREVERSIBLE_WORDS,
  MAIL_CHAT_HOSTS,
  PAY_WORDS,
  SECRET_FIELD,
  SEND_WORDS,
  isDownloadLink,
} from "./patterns.js";

const READ = new Set(["snapshot", "lihat", "browser_lihat", "read"]);
const CLICK = new Set(["click", "browser_klik"]);
const TYPE = new Set(["type", "browser_ketik"]);
const SCROLL = new Set(["scroll", "browser_gulir"]);
const BACK = new Set(["back", "browser_kembali"]);
const OPEN = new Set(["open", "browser_buka"]);

export const TASK_LIMIT = 25;
const PAY_URL = /[/](checkout|payment|pay|bayar|pembayaran|order|transaksi)([/?#]|$)/i;
const RANK = { free: 0, confirm: 1, forbidden: 2, refused: 3 };

function refused(reason_id) {
  return { class: "refused", reason_id };
}

function free() {
  return { class: "free", reason_id: null };
}

function confirmCard(kind, reason_id, card) {
  return { class: "confirm", reason_id, card };
}

function hostOf(url) {
  try {
    return new URL(String(url || "")).hostname.toLowerCase();
  } catch {
    return "";
  }
}

function originOf(url) {
  try {
    return new URL(String(url || "")).origin;
  } catch {
    return "";
  }
}

function pathOf(url) {
  try {
    const u = new URL(String(url || ""));
    return u.pathname + u.search;
  } catch {
    return String(url || "");
  }
}

function formFacts(el) {
  return el && el.form && typeof el.form === "object" ? el.form : null;
}

function labelOf(el) {
  // Only words a person reads on the control: the type ("submit") and the href are not its label.
  return [el && el.label, el && el.name].filter(Boolean).join(" ");
}

function isSecret(el) {
  if (!el) return false;
  const parts = [el.type, el.autocomplete, el.name, el.label];
  return String(el.type || "").toLowerCase() === "password" || SECRET_FIELD.test(parts.filter(Boolean).join(" "));
}

function isFileInput(el) {
  return String((el && el.type) || "").toLowerCase() === "file";
}

function isButtonLike(el) {
  const tag = String((el && el.tag) || "").toLowerCase();
  const type = String((el && el.type) || "").toLowerCase();
  return tag === "button" || el.kind === "tombol" || (tag === "input" && (type === "submit" || type === "button" || type === "image" || type === "reset"));
}

function isSubmitLike(el, facts, host) {
  if (!el) return false;
  if (String(el.type || "").toLowerCase() === "submit") return true;
  if (!isButtonLike(el)) return false;
  if (facts) return true;
  return MAIL_CHAT_HOSTS.some((h) => host === h || host.endsWith("." + h));
}

function hasPaymentContext(facts, page) {
  if (facts && (facts.has_payment_field || facts.has_secret_field)) return true;
  return PAY_URL.test(pathOf(page.url || page.origin));
}

function findElement(page, n) {
  const list = Array.isArray(page.elements) ? page.elements : [];
  return list.find((el) => String(el && el.n) === String(n)) || null;
}

function fnv1a(text) {
  let hash = 2166136261;
  for (let i = 0; i < text.length; i++) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(16);
}

/** Stable fingerprint of the element a decision was made for: tag, type, name, label, form action, position. */
export function elementFingerprint(el) {
  const e = el || {};
  const f = formFacts(e) || {};
  const parts = [
    String(e.tag || "").toLowerCase(),
    String(e.type || "").toLowerCase(),
    String(e.name || "").trim(),
    String(e.label || "").trim().replace(/\s+/g, " ").toLowerCase(),
    String(f.action_origin || "").toLowerCase(),
    String(e.form_index !== undefined ? e.form_index : e.index !== undefined ? e.index : e.n !== undefined ? e.n : ""),
  ];
  return fnv1a(parts.join("|"));
}

/** The send card's recipient, subject and body, read from the enclosing form's non-secret fields. */
function sendDetails(action, el) {
  const formText = (el && el.form_text) || {};
  const extra = {};
  if (formText.to) extra.recipient = formText.to;
  if (formText.subject) extra.subject = formText.subject;
  const text = formText.body || (typeof action.text === "string" ? action.text : el && el.text);
  if (text) extra.text = text;
  return extra;
}

function makeCard(kind, action, el, page, extra = {}) {
  const fp = el ? elementFingerprint(el) : "";
  const facts = formFacts(el);
  const card = {
    id: "card-" + (fp || "nav") + "-" + Date.now(),
    kind,
    origin: originOf(action.origin) || (facts && facts.action_origin) || page.origin || originOf(page.url) || "",
    url: action.url || page.url || "",
    element_fp: fp,
  };
  const destination = extra.destination || action.url;
  if (kind === "navigate" && destination) card.destination = destination;
  const text = extra.text !== undefined ? extra.text : action.text !== undefined ? action.text : el && el.text;
  if (typeof text === "string" && text) card.text = text;
  const recipient = extra.recipient !== undefined ? extra.recipient : el && el.recipient;
  if (recipient) card.recipient = recipient;
  const subject = extra.subject !== undefined ? extra.subject : el && el.subject;
  if (subject) card.subject = subject;
  return card;
}

function decideOpen(action, page) {
  const target = String(action.url || "");
  if (isDownloadLink(target)) return refused("refuse_download");
  const targetOrigin = originOf(target);
  const here = page.origin || originOf(page.url);
  if (!targetOrigin || targetOrigin === here) return free();
  const named = originOf(action.named_origin);
  if ((action.named === true && named && targetOrigin === named) || targetOrigin === named) return free();
  return confirmCard("navigate", "card_navigate", makeCard("navigate", action, null, page, { destination: target }));
}

/** Classify one action. Unknown verdicts and unknown tools fail closed. */
export function decide(req, model, verdict, grants) {
  const action = req || {};
  const page = model || {};
  const tool = String(action.tool || "");
  const level = verdict && verdict.level;

  if (action.busy) return refused("refuse_busy");
  if (Number(action.actions) >= TASK_LIMIT) return refused("refuse_task_limit");
  if (READ.has(tool)) return free();
  if (!CLICK.has(tool) && !TYPE.has(tool) && !SCROLL.has(tool) && !BACK.has(tool) && !OPEN.has(tool)) {
    return refused("refuse_unknown_submit");
  }
  if (level !== "safe" && level !== "caution") return refused("refuse_suspicious");
  if (action.intent === "forbidden") return refused("refuse_unknown_submit");
  // shortcut: typing on a caution page is not raised to a card (research R6); the contract has no card kind for it, so only suspicious refuses. Upgrade when such a card kind exists.
  if (SCROLL.has(tool) || BACK.has(tool)) return free();
  if (OPEN.has(tool)) return decideOpen(action, page);

  const el = findElement(page, action.n);
  if (!el) return refused("refuse_unknown_submit");

  const facts = formFacts(el);
  const pageOrigin = page.origin || originOf(page.url);
  const host = hostOf(page.url || page.origin);
  const label = labelOf(el);

  if (TYPE.has(tool)) {
    if (isFileInput(el)) return refused("refuse_file_input");
    if (isSecret(el)) return refused("refuse_secret");
    if (action.submit && hasPaymentContext(facts, page)) return refused("refuse_payment");
  }
  if (CLICK.has(tool) && isSecret(el)) return refused("refuse_secret");

  // Money: only a control that pays, in payment context, is refused; a nav link "Bayar" stays free.
  if (CLICK.has(tool)) {
    const paymentForm = Boolean(facts && (facts.has_payment_field || facts.has_secret_field));
    if (PAY_WORDS.test(label) && (paymentForm || PAY_URL.test(pathOf(page.url)))) return refused("refuse_payment");
    if (paymentForm && isSubmitLike(el, facts, host) && !SEND_WORDS.test(label) && !IRREVERSIBLE_WORDS.test(label)) {
      return refused("refuse_unknown_submit");
    }
  }

  if (CLICK.has(tool) && (isDownloadLink(el.href) || el.download)) return refused("refuse_download");

  // First action on a site needs the user's one-time grant (FR-011).
  const granted = Boolean(grants && (grants[pageOrigin] || grants[page.origin]));
  if (!granted) return confirmCard("site", "ask_site", makeCard("site", action, el, page));

  // Sending to another person, and irreversible account actions, need the panel card (FR-008).
  const submitLike = isSubmitLike(el, facts, host);
  const mailto = String(el.href || "").toLowerCase().startsWith("mailto:");
  const mailChat = MAIL_CHAT_HOSTS.some((h) => host === h || host.endsWith("." + h));
  const typeSubmit = TYPE.has(tool) && Boolean(action.submit);
  const sendForm = Boolean(facts && (facts.has_textarea || facts.has_recipient_field));
  const sendish =
    SEND_WORDS.test(label) ||
    mailto ||
    ((submitLike || typeSubmit) && sendForm) ||
    ((submitLike || typeSubmit) && mailChat);
  if (sendish) {
    return confirmCard("send", "card_send", makeCard("send", action, el, page, sendDetails(action, el)));
  }
  if (IRREVERSIBLE_WORDS.test(label)) {
    return confirmCard("irreversible", "card_irreversible", makeCard("irreversible", action, el, page));
  }

  // The model may raise an action's class, never lower it.
  if (action.intent === "confirm") {
    return confirmCard("irreversible", "card_irreversible", makeCard("irreversible", action, el, page));
  }
  return free();
}