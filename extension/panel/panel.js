// The side panel: sign in with the phone's QR, then talk about the page in front of you. Reading the
// page, checking it and every action happen in the background worker (src/background.js); this file
// only renders what it hears and sends the user's own answers back.

import { reasonText } from "../src/reasons.js";
import { startSignIn, pollSignIn, token, signOut, QR_PREFIX } from "../src/auth.js";
import { qrMatrix } from "./qr.js";

const $ = (id) => document.getElementById(id);
const t = (key, subs) => chrome.i18n.getMessage(key, subs) || key;

// Icons carry no information alone: each verdict chip also shows its word.
const ICONS = {
  check:
    '<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m5 13 4 4L19 7"/></svg>',
  warn:
    '<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 2 21h20L12 3Z"/><path d="M12 9v5m0 3h.01"/></svg>',
  shield:
    '<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6l-8-3Z"/><path d="M12 9v4m0 3h.01"/></svg>',
};

const VERDICTS = {
  safe: ["chip--safe", "verdictSafe", "check"],
  caution: ["chip--caution", "verdictCaution", "warn"],
  suspicious: ["chip--suspicious", "verdictSuspicious", "shield"],
};

// A failed request speaks in the panel's own words; every other reason id comes from reasons.js.
const ERROR_TEXT = {
  signed_out: "signedOutNotice",
  quota: "quotaExceeded",
  subscription: "subscriptionInactive",
  unreachable: "errorUnreachable",
  failed: "errorGeneric",
};

const el = {
  title: $("title"),
  subtitle: $("subtitle"),
  verdict: $("verdict"),
  signOut: $("sign-out"),
  signin: $("view-signin"),
  notice: $("signin-notice"),
  signinTitle: $("signin-title"),
  signinIntro: $("signin-intro"),
  qrWrap: $("qr-wrap"),
  qr: $("qr"),
  signinState: $("signin-state"),
  signinCode: $("signin-code"),
  signinRetry: $("signin-retry"),
  chat: $("view-chat"),
  messages: $("messages"),
  reasons: $("verdict-reasons"),
  empty: $("empty"),
  emptyTitle: $("empty-title"),
  emptyBody: $("empty-body"),
  ask: $("ask"),
  askTitle: $("ask-title"),
  askFacts: $("ask-facts"),
  askNote: $("ask-note"),
  askOk: $("ask-ok"),
  askNo: $("ask-no"),
  composer: $("composer"),
  stop: $("stop"),
  form: $("form"),
  input: $("input"),
  inputLabel: $("input-label"),
  send: $("send"),
};

const state = { signedIn: false, busy: false, pending: null, poll: 0, timer: null, countdown: null };

// ---- text ----

function labels() {
  document.documentElement.lang = chrome.i18n.getUILanguage();
  document.title = t("appName");
  el.title.textContent = t("appName");
  el.signinTitle.textContent = t("signInTitle");
  el.signinIntro.textContent = t("signInIntro");
  el.signinState.textContent = t("signInMakingCode");
  el.signinRetry.textContent = t("signInRetry");
  el.qr.setAttribute("aria-label", t("signInCodeLabel"));
  el.signinCode.setAttribute("aria-label", t("signInCodeLabel"));
  el.emptyTitle.textContent = t("chatEmptyTitle");
  el.emptyBody.textContent = t("chatEmptyBody");
  el.stop.textContent = t("stop");
  el.send.textContent = t("send");
  el.input.placeholder = t("inputPlaceholder");
  el.inputLabel.textContent = t("inputLabel");
  el.input.setAttribute("aria-label", t("inputLabel"));
  el.signOut.textContent = t("signOut");
}

// ---- views ----

function showView(which) {
  el.signin.hidden = which !== "signin";
  el.chat.hidden = which !== "chat";
  el.composer.hidden = which !== "chat";
}

// ---- talking to the background worker ----

function request(message) {
  return new Promise((resolve) => {
    try {
      chrome.runtime.sendMessage(message, (reply) => {
        void chrome.runtime.lastError; // no worker listening is not an error to show
        resolve(reply);
      });
    } catch {
      resolve(undefined);
    }
  });
}

// ---- sign-in ----

function drawQr(text) {
  const { size, modules } = qrMatrix(text);
  const quiet = 4;
  const unit = 4;
  const dim = (size + quiet * 2) * unit;
  const canvas = el.qr;
  canvas.width = dim;
  canvas.height = dim;
  const style = getComputedStyle(document.documentElement);
  const ctx = canvas.getContext("2d");
  ctx.fillStyle = style.getPropertyValue("--qr-light").trim();
  ctx.fillRect(0, 0, dim, dim);
  ctx.fillStyle = style.getPropertyValue("--qr-dark").trim();
  for (let r = 0; r < size; r++) {
    for (let c = 0; c < size; c++) {
      if (modules[r][c]) ctx.fillRect((c + quiet) * unit, (r + quiet) * unit, unit, unit);
    }
  }
}

/** Draws the QR; false when it could not be drawn (the code text is still shown). */
function showCode(code) {
  el.signinCode.textContent = code;
  try {
    drawQr(QR_PREFIX + code);
    el.qrWrap.hidden = false;
    return true;
  } catch {
    el.qrWrap.hidden = true;
    return false;
  }
}

function signInProblem() {
  clearTimeout(state.timer);
  el.signinState.textContent = t("signInFailed");
  el.signinState.classList.add("error-text");
  el.signinRetry.hidden = false;
}

async function signInFlow() {
  const generation = ++state.poll;
  clearTimeout(state.timer);
  el.signinRetry.hidden = true;
  el.signinState.classList.remove("error-text");
  el.signinState.textContent = t("signInMakingCode");
  el.signinCode.textContent = "";
  el.qrWrap.hidden = false;

  let code;
  try {
    code = await startSignIn();
  } catch {
    return signInProblem();
  }
  if (generation !== state.poll) return;
  const drawn = showCode(code.code);
  el.signinState.textContent = drawn ? t("signInWaiting") : t("signInNoQr");
  state.timer = setTimeout(() => waitForPhone(code, generation), 2000);
}

async function waitForPhone(code, generation) {
  if (generation !== state.poll) return;
  let answer;
  try {
    answer = await pollSignIn(code);
  } catch {
    return signInProblem();
  }
  if (generation !== state.poll) return;
  if (answer === "expired") {
    el.signinState.textContent = t("signInExpired");
    return signInFlow();
  }
  if (answer) return signedIn();
  state.timer = setTimeout(() => waitForPhone(code, generation), 2000);
}

async function signedIn() {
  clearTimeout(state.timer);
  state.signedIn = true;
  el.notice.hidden = true;
  el.signOut.hidden = false;
  showView("chat");
  refreshEmpty();
  const current = await request({ type: "state" });
  if (current && typeof current === "object") applyState(current);
}

async function restartSignIn(notice) {
  state.poll += 1;
  clearTimeout(state.timer);
  clearInterval(state.countdown);
  state.signedIn = false;
  state.busy = false;
  state.pending = null;
  el.ask.hidden = true;
  el.stop.hidden = true;
  el.verdict.hidden = true;
  el.reasons.hidden = true;
  el.reasons.replaceChildren();
  el.subtitle.hidden = true;
  el.signOut.hidden = true;
  el.messages.replaceChildren();
  el.notice.textContent = notice;
  el.notice.hidden = !notice;
  showView("signin");
  await signInFlow();
}

// ---- chat ----

function scrollDown() {
  const last = el.messages.lastElementChild;
  if (last) last.scrollIntoView({ block: "nearest" });
}

function refreshEmpty() {
  el.empty.hidden = el.messages.children.length > 0;
}

function bubble(who, text, note, isError) {
  if (typeof text !== "string" || !text) return;
  const item = document.createElement("li");
  item.className = who === "user" ? "msg msg--user" : "msg";
  const body = document.createElement("p");
  body.textContent = text;
  if (isError) body.classList.add("error-text");
  item.append(body);
  if (note) {
    const more = document.createElement("p");
    more.className = "msg-note";
    more.textContent = note;
    item.append(more);
  }
  el.messages.append(item);
  refreshEmpty();
  scrollDown();
}

function step(text) {
  if (typeof text !== "string" || !text) return;
  const item = document.createElement("li");
  item.className = "step";
  item.textContent = text;
  el.messages.append(item);
  refreshEmpty();
  scrollDown();
}

function thinking(on) {
  const current = $("thinking");
  if (on && !current) {
    const item = document.createElement("li");
    item.className = "step";
    item.id = "thinking";
    item.textContent = t("thinking");
    el.messages.append(item);
    refreshEmpty();
    scrollDown();
    return;
  }
  if (!on && current) current.remove();
}

function setBusy(busy) {
  state.busy = busy;
  el.stop.hidden = !busy;
  el.stop.disabled = false;
  el.send.disabled = busy;
  thinking(busy);
}

function setVerdict(verdict, title, url) {
  const level = typeof verdict === "string" ? verdict : verdict && verdict.level;
  const meta = VERDICTS[level];
  if (!meta) return;
  const [className, key, icon] = meta;
  el.verdict.className = "chip " + className;
  el.verdict.replaceChildren();
  const holder = document.createElement("span");
  holder.innerHTML = ICONS[icon]; // a constant svg string, never page or server text
  const word = document.createElement("span");
  word.textContent = t(key);
  el.verdict.append(holder, word);
  el.verdict.setAttribute("aria-label", t("verdictLabel") + ": " + t(key));
  el.verdict.hidden = false;

  // the plain reasons, at most three, so a cautious verdict says why
  const findings = Array.isArray(verdict && verdict.findings) ? verdict.findings : [];
  const seen = new Set();
  const lines = [];
  for (const finding of findings) {
    const reason = finding && finding.reason_id;
    if (!reason || seen.has(reason)) continue;
    seen.add(reason);
    lines.push(reasonText(reason));
  }
  el.reasons.replaceChildren();
  for (const line of lines.slice(0, 3)) {
    const item = document.createElement("li");
    item.className = "step";
    item.textContent = line;
    el.reasons.append(item);
  }
  el.reasons.hidden = level === "safe" || lines.length === 0;
  if (title || url) {
    el.subtitle.textContent = title || url;
    el.subtitle.title = url || title || "";
    el.subtitle.hidden = false;
  }
}

function applyState(current) {
  if (current.verdict) setVerdict(current.verdict, current.title, current.url);
  if (current.site_ask) showSite(current.site_ask);
  if (current.card) showCard(current.card);
  if (current.running) setBusy(true);
  if (Array.isArray(current.steps)) {
    for (const line of current.steps) step(typeof line === "string" ? line : line && line.text);
  }
}

// ---- the card above the composer: a confirmation or the first-use site question ----

function fillFacts(facts) {
  el.askFacts.replaceChildren();
  for (const [name, value, quote] of facts) {
    const dt = document.createElement("dt");
    dt.textContent = name;
    const dd = document.createElement("dd");
    dd.textContent = value;
    if (quote) dd.className = "quote";
    el.askFacts.append(dt, dd);
  }
  el.askFacts.hidden = facts.length === 0;
}

function openCard(kind, title, facts, ok, no) {
  state.pending = kind;
  el.askTitle.textContent = title;
  fillFacts(facts);
  el.askOk.textContent = ok;
  el.askNo.textContent = no;
  el.askOk.hidden = false;
  el.askOk.disabled = false;
  el.askNo.disabled = false;
  el.ask.hidden = false;
}

function showCard(card) {
  if (!card) return;
  clearInterval(state.countdown);
  const titles = {
    send: "cardSendTitle",
    irreversible: "cardIrreversibleTitle",
    navigate: "cardNavigateTitle",
  };
  const facts = [];
  if (card.origin) facts.push([t("cardOrigin"), card.origin]);
  if (card.destination) facts.push([t("cardDestination"), card.destination]);
  if (card.recipient) facts.push([t("cardRecipient"), card.recipient]);
  if (card.subject) facts.push([t("cardSubject"), card.subject]);
  if (card.text) facts.push([t("cardText"), card.text, true]);
  openCard({ kind: "confirm", id: card.id }, t(titles[card.kind] || "cardSendTitle"), facts, t("confirm"), t("cancel"));
  countdown(card.expires_at);
}

function showSite(origin) {
  clearInterval(state.countdown);
  const facts = origin ? [[t("cardOrigin"), origin]] : [];
  openCard({ kind: "site", origin }, t("siteAskTitle", [origin || ""]), facts, t("siteAllow"), t("siteDeny"));
  el.askNote.textContent = "";
}

function countdown(expiresAt) {
  clearInterval(state.countdown);
  const end = expiresAt
    ? expiresAt > 1e12
      ? expiresAt
      : expiresAt * 1000
    : Date.now() + 120000;
  const tick = () => {
    const left = Math.ceil((end - Date.now()) / 1000);
    if (left > 0) {
      el.askNote.textContent = t("cardExpiresIn", [String(left)]);
      return;
    }
    clearInterval(state.countdown);
    state.pending = null;
    el.askNote.textContent = t("cardVoid");
    el.askOk.hidden = true;
    el.askNo.textContent = t("close");
  };
  tick();
  state.countdown = setInterval(tick, 1000);
}

function hideCard() {
  clearInterval(state.countdown);
  state.pending = null;
  el.ask.hidden = true;
  el.askNote.textContent = "";
  el.askOk.hidden = false;
  el.askOk.disabled = false;
  el.askNo.disabled = false;
}

function answer(yes) {
  const pending = state.pending;
  hideCard();
  if (!pending) return;
  const reply = yes ? "yes" : "no";
  if (pending.kind === "site") request({ type: "site", origin: pending.origin, answer: reply });
  else request({ type: "confirm", id: pending.id, answer: reply });
}

// ---- events from the background worker ----

function onEvent(event) {
  if (!event || !event.k) return;
  switch (event.k) {
    case "step":
      step(event.text);
      break;
    case "reply":
      bubble("sora", event.text);
      break;
    case "refused": {
      const reason = reasonText(event.reason_id);
      const words = event.text && event.text !== reason ? event.text : reason;
      bubble("sora", words, words === reason ? "" : reason);
      break;
    }
    case "card":
      showCard(event.card);
      break;
    case "site_ask":
      showSite(event.origin);
      break;
    case "verdict":
      setVerdict(event.verdict, event.title, event.url);
      break;
    case "busy":
      setBusy(true);
      break;
    case "done":
      setBusy(false);
      hideCard();
      break;
    case "signed_out":
      restartSignIn(t("signedOutNotice"));
      break;
    case "error": {
      const known = ERROR_TEXT[event.reason_id];
      const key = known || (/^error\./.test(event.reason_id || "") ? "errorGeneric" : "");
      bubble("sora", key ? t(key) : reasonText(event.reason_id), "", true);
      break;
    }
    default:
      break;
  }
}

// ---- the composer ----

function submit() {
  const text = el.input.value.trim();
  if (!text || !state.signedIn || state.busy) return;
  el.input.value = "";
  el.input.style.height = "";
  bubble("user", text);
  request({ type: "ask", text });
}

el.form.addEventListener("submit", (event) => {
  event.preventDefault();
  submit();
});

el.input.addEventListener("keydown", (event) => {
  if (event.key === "Enter" && !event.shiftKey) {
    event.preventDefault();
    submit();
  }
});

el.input.addEventListener("input", () => {
  el.input.style.height = "auto";
  el.input.style.height = Math.min(el.input.scrollHeight, 128) + "px";
});

el.stop.addEventListener("click", () => {
  el.stop.disabled = true;
  request({ type: "stop" });
});

el.askOk.addEventListener("click", () => answer(true));
el.askNo.addEventListener("click", () => answer(false));
el.signinRetry.addEventListener("click", () => signInFlow());

el.signOut.addEventListener("click", async () => {
  await signOut();
  await restartSignIn("");
});

chrome.runtime.onMessage.addListener((message) => {
  if (message && message.type === "event") onEvent(message.event);
});

async function init() {
  labels();
  el.empty.hidden = false;
  showView("signin");
  const saved = await token();
  if (saved) await signedIn();
  else await signInFlow();
}

init();
