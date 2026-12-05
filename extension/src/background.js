// Sorarin extension: connects to the Sora hub on this computer (through sorarin-bridge) and runs its commands
// in the active tab of this, the user's normal browser profile. Commands: open, snapshot, click, type, scroll,
// back. Replies {id, ok, result | error}.
// Talks to the hub through the native-messaging bridge (sorarin-bridge): an open native port keeps this
// service worker alive, and the bridge does the reconnecting while the hub is down.
const HOST = "dev.sorarin.bridge";
let port = null;

function connect() {
  port = chrome.runtime.connectNative(HOST);
  port.onMessage.addListener(async (msg) => {
    if (!msg || msg.id === undefined) return;
    try {
      port.postMessage({ id: msg.id, ok: true, result: await run(msg) });
    } catch (err) {
      port.postMessage({ id: msg.id, ok: false, error: String(err && err.message ? err.message : err) });
    }
  });
  port.onDisconnect.addListener(() => {
    port = null;
    setTimeout(connect, 2000);
  });
}
connect();
// Without a startup listener the service worker never runs after the browser starts, so connect() above never ran.
chrome.runtime.onStartup.addListener(() => {});
chrome.runtime.onInstalled.addListener(() => {});

async function activeTab() {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!tab) throw new Error("tidak ada tab aktif");
  return tab;
}

async function inPage(fn, args = []) {
  const tab = await activeTab();
  const [res] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: fn, args });
  return res.result;
}

/** Wait until the tab has finished loading (navigation after a click or submit). */
async function settle(tabId) {
  for (let i = 0; i < 40; i++) {
    const t = await chrome.tabs.get(tabId);
    if (t.status === "complete") return;
    await new Promise((r) => setTimeout(r, 250));
  }
}

/** After a click: has the tab started making sound (a video playing)? The hub then stays quiet. */
async function playing(tabId) {
  for (let i = 0; i < 10; i++) {
    if ((await chrome.tabs.get(tabId)).audible) return " · MEDIA_DIPUTAR: tab sekarang memutar video/suara";
    await new Promise((r) => setTimeout(r, 200));
  }
  return "";
}

async function run(msg) {
  switch (msg.cmd) {
    case "open": {
      const tab = await chrome.tabs.create({ url: msg.url, active: true });
      await settle(tab.id);
      return "terbuka";
    }
    case "snapshot":
      await settle((await activeTab()).id); // a page still loading (browser just started) has nothing to read yet
      return await inPage(snapshot);
    case "click": {
      const out = await inPage(clickEl, [msg.n]);
      await new Promise((r) => setTimeout(r, 600));
      const id = (await activeTab()).id;
      await settle(id);
      return out + (await playing(id));
    }
    case "type": {
      const out = await inPage(typeEl, [msg.n, msg.text, msg.submit]);
      await new Promise((r) => setTimeout(r, 600));
      await settle((await activeTab()).id);
      return out;
    }
    case "scroll":
      return await inPage((down) => {
        window.scrollBy({ top: (down ? 1 : -1) * window.innerHeight * 0.8, behavior: "instant" });
        return "digulir";
      }, [msg.down]);
    case "back": {
      const tab = await activeTab();
      await chrome.tabs.goBack(tab.id);
      await new Promise((r) => setTimeout(r, 600));
      await settle(tab.id);
      return "kembali";
    }
    default:
      throw new Error("perintah tidak dikenal: " + msg.cmd);
  }
}

// ---- these run inside the page (no access to anything above) ----

/** Title, URL, visible text and the numbered elements one can click or fill, for the model. */
function snapshot() {
  const sel = 'a[href], button, input:not([type=hidden]), textarea, select, [role=button], [role=link], [role=tab], [role=menuitem], [role=option], [contenteditable=true], ytd-thumbnail, [tabindex]:not([tabindex="-1"])';
  const seen = new Set();
  const items = [];
  let n = 0;
  for (const el of document.querySelectorAll(sel)) {
    const r = el.getBoundingClientRect();
    if (r.width < 4 || r.height < 4) continue;
    const st = getComputedStyle(el);
    if (st.visibility === "hidden" || st.display === "none" || st.opacity === "0") continue;
    // near the viewport only: the model reads what a person would see (plus a screen below)
    if (r.bottom < -50 || r.top > window.innerHeight * 2) continue;
    const label = (el.getAttribute("aria-label") || el.getAttribute("title") || el.innerText || el.value || el.getAttribute("placeholder") || el.getAttribute("alt") || "").trim().replace(/\s+/g, " ").slice(0, 90);
    const tag = el.tagName.toLowerCase();
    const kind = tag === "a" ? "link" : tag === "input" || tag === "textarea" || el.isContentEditable ? "kolom" : tag === "select" ? "pilihan" : "tombol";
    if (!label && kind !== "kolom") continue;
    const key = kind + label;
    if (seen.has(key)) continue;
    seen.add(key);
    n += 1;
    el.setAttribute("data-sora", String(n));
    items.push(`[${n}] ${kind}: ${label || "(kosong)"}`);
    if (n >= 120) break;
  }
  const text = (document.body.innerText || "").replace(/\s+/g, " ").slice(0, 1500);
  return `Judul: ${document.title}\nURL: ${location.href}\nTeks: ${text}\nElemen:\n${items.join("\n")}`;
}

function clickEl(n) {
  const el = document.querySelector(`[data-sora="${n}"]`);
  if (!el) throw new Error(`elemen ${n} tidak ada lagi, panggil browser_lihat dulu`);
  el.scrollIntoView({ block: "center" });
  el.click();
  return `diklik: ${n}`;
}

function typeEl(n, text, submit) {
  const el = document.querySelector(`[data-sora="${n}"]`);
  if (!el) throw new Error(`elemen ${n} tidak ada lagi, panggil browser_lihat dulu`);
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
  return `diketik ke ${n}${submit ? " dan dikirim" : ""}`;
}
