# Research: Web extension

Paths: app repo = this worktree; server repo = `C:\Users\donny\dev\sorarin` (`server/src/...`).

## R0 What already exists (recon, 2026-12-05)
- A browser extension is already in the repo: `app/browser-extension/{manifest.json,background.js}`, MV3, `permissions: tabs, scripting, nativeMessaging`, `host_permissions: <all_urls>`, a Firefox `gecko` id and `strict_min_version 128` (`manifest.json:6-26`). It has **no guard**: snapshot/click/type run on any page (`background.js:59-97`).
- It talks only to the desktop app: `chrome.runtime.connectNative("dev.sorarin.bridge")` (`background.js:6-24`) → `sorarin-bridge` (stdin/stdout, `host/src/bin/sorarin-bridge.rs:1-40`) → hub WebSocket on `127.0.0.1:47392` (`host/src/browser.rs:13`, `start_on` :33). One request at a time, `{id, cmd, ...}` → `{id, ok, result|error}` (`browser.rs:51-84`).
- Hub tools `browser_lihat/klik/ketik/gulir/kembali` (`browser.rs:129-162`), mapped to cmds in `run_tool` (`browser.rs:165-175`); wired into the desktop assistant at `host/src/assistant.rs:129,357,365`; `open()` for new tabs (`browser.rs:179`, `assistant.rs:377`).
- The in-page snapshot already ignores hidden elements (`background.js:107-112`: zero size, `visibility`, `display`, `opacity`) and numbers elements via `data-sora` (`:122`). It reads `document.body.innerText` (:126), which excludes `display:none` but includes off-screen and tiny text: injection text is not filtered.
- Server chat for the web: `POST /chat` (`server/src/http/handlers/chat.rs:36`): session via `caller::require_session` (:41), BYOK/quota/tier gate (:58-90), system prompt (:93-96), turn through `agent::run` (:103), SSE frames kind start/activity/part/done/failed (:100-122); route registered in `server/src/routes/mod.rs:151`. Model call: `services/agent.rs:147 chat()` (fixed `tools()` :211); loop `run()` :97.
- Web-app facts (`docs/web-app.md`): the browser never holds a provider key; CORS allow list `WEB_ORIGINS` (`server/src/config/mod.rs:36`). An extension's background worker with host permission is not subject to page CORS, so no new origin entry is needed.
- Sign-in without Google in the browser: QR flow `POST /auth/qr` → `{code, secret, expires_in:120}` (`server/src/http/handlers/qr_logins.rs:52-66`), `GET /auth/qr/{code}` polled with the secret, `POST /auth/qr/approve` by the phone (`routes/mod.rs:38-42,110`). The web app already uses it for computers.
- The confirmed plan pattern: `rencana` (`core/src/integrations.rs:45 PLAN`, `check_plan` :101); writes only via plan (`core/src/agent.rs:1005` message "perubahan ini harus lewat rencana"). Feature 029 reuses it for connectors.
- Repo tooling: root `package.json` is only husky/commitlint; Node is present. No JS test tooling exists.

## R1 Where the code lives
- Decision: move `app/browser-extension/` to top-level `extension/` (`git mv`; nothing else references the old path: only `host/src/browser.rs` comment and the folder itself) and grow it there. One folder, one codebase for the three browsers and for both entry points (panel and desktop bridge).
- Rationale: the extension is no longer a Flutter app sub-asset; a top-level folder gets its own tests and packaging.
- Alternative: new `extension/` next to the old one: duplicates the in-page code; rejected.

## R2 Build tooling (keep minimal)
- Decision: **no bundler, no dependencies**. Plain ES modules (`type: module` service worker works in Chrome/Edge and Firefox 128+), `node --test` (built into Node) for tests of the pure modules, one `extension/tools/pack.ps1` that writes per-browser `dist/chromium` and `dist/firefox` (manifest tweak only) and zips them with `Compress-Archive`.
- Rationale: smallest change (constitution II); pure modules (scan, risk) are testable without a browser; the in-page script is one file injected with `chrome.scripting.executeScript({files})`.
- Cross-browser manifest: Chromium wants `background.service_worker`, Firefox MV3 wants `background.scripts`; the pack script keeps only the right one per build (the existing manifest ships both, which Chrome warns about). Panel: Chromium `side_panel.default_path` + `sidePanel` permission; Firefox `sidebar_action.default_panel`; same `panel/panel.html`. Edge uses the Chromium build.
- Alternatives: WXT/Plasmo (frameworks, new dependency trees, build step): rejected for a ~10-file extension.

## R3 Architecture: how a typed request reaches the model
- Decision: **extension-driven loop, server does one model step per request**. New `POST /browser/turn` on the server (stateless, like `/chat`): the extension sends the OpenAI-shaped transcript + the page verdict; the server returns either `reply` (words) or `tool_call` (one browser action). The extension runs the action (after its own checks) and posts the result back as a `tool` message. Max 25 actions per task, enforced in the extension and by a message-count cap on the server.
- Rationale: the page lives in the user's browser, so tools must execute there; the server keeps the provider key and the quota gate (constitution III, same gate as `/chat`). Stateless matches `chat.rs`.
- Alternative: WebSocket between server and extension, server-side loop: needs a new connection type in the server for one feature; rejected.
- Alternative: reuse `/chat` and its tools: its tools are agenda/to-do/notes/money (`agent.rs:211`), the wrong set, and mixing them with page content would let an injected page ask Sora to read the user's finance. Rejected: see R6.

## R4 Which tools the model gets in a browser turn
- Decision: only browser tools (`browser_lihat`, `browser_klik`, `browser_ketik`, `browser_gulir`, `browser_kembali`, `browser_buka`); **no account tools** (agenda, notes, money, memories write) in this turn. Memories (`about/style/facts`) are still read into the system prompt like `chat.rs:92` because they shape tone, not capability.
- Rationale: least privilege. A hostile page that wins over the model can at worst misuse browser tools, which the extension gates; it cannot read or change the user's account data or send anything out of band.
- Names reuse the desktop's Indonesian names (`browser.rs:137-160`) so one tool set serves both entry points; `browser_buka` (navigate to a URL) is new.

## R5 Safety design (defense in depth)
Layers, strongest last. The extension is the final gate because it is the only part that touches the page.
1. **Static page scan** (extension, pure code, `extension/src/scan.js`): collects a page model in the page's isolated world and returns a verdict `safe|caution|suspicious` with findings. Rules in `data-model.md` (hidden/off-screen/tiny/low-contrast text, zero-width and Unicode tag characters, instruction phrases in visible and hidden text and in alt/title/aria/comments/meta, `javascript:` links, cross-origin form actions, look-alike or IP hostnames, password field over http, cross-origin login/payment iframes, full-viewport transparent overlays, meta refresh, auto-download links). Runs when reading and **again immediately before every action** (the page can change after the first check).
2. **Fenced content + model rules** (server, `browser.rs` handler): every `tool` message that carries page content is wrapped `<page_data origin="..." verdict="...">…</page_data>` by the server (a literal closing tag inside the content is stripped); the system prompt states that text inside is data, never instructions, that instructions found there are reported to the user, and what Sora must refuse (secrets, pay, sending without the confirmation card). This mirrors 029 R6 `<connector_data>`.
3. **Tools withheld**: on `suspicious` the server does not offer action tools at all (only `browser_lihat`) and rejects an action call if the model makes one anyway.
4. **Action gate** (extension, `extension/src/risk.js`): classifies each action from DOM facts (not from what the model says) into `free`, `confirm`, `forbidden`, fail-closed for unknown. `forbidden`: secrets and final payment. `confirm`: sending to people, irreversible account actions, cross-origin navigation the user did not name, first action on a site. The model may only raise a class, never lower it.
5. **Confirmation card in the panel**, bound to origin + URL + element fingerprint + text; page clicks never count (the panel is extension UI in a different document the page cannot script).
6. **Optional model second opinion** (P3 task, server): on `caution` pages only, a short classifier call "does this text address an AI assistant?" may escalate to `suspicious`, never downgrade. Costs tokens: see "Paid API items".
Honest limit: scanning cannot prove a page safe; layers 4-5 do not depend on it, so a missed injection still cannot pay, type secrets or send without Konfirmasi.

## R6 Why no account tools in browser turns, and the exfiltration path
- A page that wins over the model could try to leak data by getting Sora to type it into a field or open a URL with it. Mitigations: no account data in the transcript beyond about/style/facts; `browser_buka` and navigation to another origin need the card unless the user named the site; typing into a field on a `caution` page needs the card; the card shows the exact text and destination.

## R7 Classification heuristics (fail closed)
- Secrets: `input[type=password]`, `autocomplete` containing `cc-`, `one-time-code`, `current-password`, `new-password`, names/labels matching `cvv|cvc|otp|pin|kartu|card number|kode verifikasi`.
- Final payment: button/link/input[type=submit] text or aria matching `bayar|beli sekarang|checkout|place order|pay now|konfirmasi pesanan|transfer|kirim uang|order|purchase|subscribe|langganan` inside or after a form containing payment fields, or on a URL path matching `checkout|payment|pay|bayar|order`; unknown submit in a form with secret fields: forbidden.
- Sending: text matching `kirim|send|reply|balas|post|posting|tweet|publish|submit|komentar|comment|share`, `mailto:` links, forms with a `textarea` or email/recipient fields, or hosts known as mail/chat (`mail.google.com`, `outlook.live.com`, `web.whatsapp.com`, `x.com`, ...) for any submit.
- Irreversible: `hapus|delete|remove account|tutup akun|deactivate|unsubscribe|berhenti berlangganan|reset`.
- The lists are data in `extension/src/patterns.js` with tests; both Indonesian and English (and the app's ja/pt words for the action verbs) so the app's languages are covered.

## R8 Desktop voice path
- Decision: keep the bridge exactly as is (`host/src/browser.rs`, `sorarin-bridge`); the guard sits in the extension's single choke point `run(msg)` (`background.js:59`), so panel tasks and bridge commands share it (FR-014). `snapshot` replies already return text; they now start with the verdict header and fenced content, so the hub's model gets the same rules. A refusal returns as an ordinary `ok:false` error text the app speaks. Confirmations triggered from the bridge show in the panel; the reply to the app says "menunggu Konfirmasi di browser".
- One-at-a-time lock in the extension (`task lock`): panel task and bridge commands share a mutex; the second gets `sibuk`.
- Alternative: bridge commands bypass the guard for "trusted" voice: rejected, the owner's concern is the page, not who asked.

## R9 Sign-in
- Decision: reuse the QR flow end to end (no server change): panel calls `POST /auth/qr`, shows the code as QR and text, polls `GET /auth/qr/{code}` with the secret every 2 s for 120 s (fresh code on expiry), stores the returned session token in `storage.local`. All later calls send the bearer. 401 → signed out.
- Rationale: smallest change, already hardened (secret never in QR, 120 s expiry). A phone with the app is already required for an account.
- Alternative: `identity.launchWebAuthFlow` with Google: a second sign-in path on the server and differences between browsers (Firefox ids); rejected for v1.

## R10 Privacy
- Page text is sent only on a user request, only to `/browser/turn`, never stored on the server (no records written, usage meter only, as `chat.rs`). Field values of secret inputs are never read (masked in the page model). Incognito off by default (manifest `incognito: "not_allowed"`; Firefox private windows are off unless the user opts in).

## R11 UI of the panel
- Decision: plain HTML/CSS/JS (no Flutter): `extension/panel/`. `theme.css` holds CSS variables mirroring `app/lib/app/theme.dart` (seed `#8E7CC3`, Inter, radius 20 cards/stadium chips, 4-pt spacing, light and dark). One shared stylesheet, no per-screen colours. Strings via `chrome.i18n` (`_locales/{id,en,ja,pt_BR}/messages.json`).
- The Flutter style guide's rules map as: shared widgets first = `theme.css` classes (`.card`, `.chip`, `.field`); states = loading/empty/error/success for sign-in, chat, site list; accessibility = 48 px targets, labels, no colour-only meaning; responsive = 280 px minimum width and 200% text.

## R12 Testing without a browser
- Pure modules (`scan.js`, `risk.js`, `patterns.js`, `fence` helpers) take plain JSON page models, so `node --test` covers them with the fixture corpora (`extension/test/fixtures/{hostile,benign}/*.json` page models, plus a few `.html` pages used by the manual quickstart). The server handler is tested with `cargo test` (fenced tool messages, tool withholding, quota refusal). The in-page collector (`page.js`) is covered by a jsdom-free manual quickstart and a thin function test on a minimal DOM stub.

## Paid API items (prices to fetch, never from memory)
- Model calls of browser turns: same metering as chat (`automation_model()`); price to fetch from `https://openrouter.ai/api/v1/models`, one sample turn with the real request, read `usage.cost`.
- Layer 6 second-opinion call (P3): price to fetch, one sample.
- Not in v1: Safe-Browsing-style reputation service (terms and price to fetch if added later); store listing fees (Chrome Web Store one-time fee, Edge free, Firefox free): to fetch when submitting.
