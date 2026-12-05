# Feature Specification: Web extension (Sora in the browser)

**Feature Branch**: `031-web-extension`
**Created**: 2026-12-05
**Status**: Draft
**Input**: Owner idea #6. A browser extension like ChatGPT's: when the user asks, Sora reads the page and can operate it (click, fill, navigate). The owner stresses safety: the internet is unbounded and can hurt the user financially and materially, so Sora must check that the page is safe before acting (no injected scripts, no prompt injection, no suspicious behaviour). Owner decisions: Chrome, Edge and Firefox (Manifest V3, one codebase); the extension signs in through the user's Sora account via the Sorarin server (sign in once, works without the desktop app); when the desktop app runs, its voice commands can also drive the extension; on a suspicious page Sora may still read and summarize but refuses to act and explains why in plain words; payments, passwords and sending messages to people are high-risk and handled by design (Sora never sends email, messages or calls without confirmation).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in once and ask about the page (Priority: P1)

The user installs the extension, opens Sora's side panel and sees a sign-in code (QR) to approve with the Sora app on their phone, the same way the web app signs a computer in. After approving, the panel shows a chat. The user asks "ringkas halaman ini" or "apa syarat pengembaliannya?"; Sora reads the page the user is on and answers. Sora reads only when asked and never in the background.

**Why this priority**: Without sign-in and reading nothing else exists; reading alone is already useful and safe.

**Independent Test**: With the extension loaded in Chrome and no desktop app running, sign in, open a news article, ask for a summary: Sora answers from the page text.

**Acceptance Scenarios**:

1. **Given** the extension is installed and the user is signed out, **When** they open the panel, **Then** it shows the sign-in code with a short plain explanation and nothing else.
2. **Given** the phone approves the code, **When** the panel polls, **Then** it shows the chat within a few seconds and stays signed in after the browser restarts.
3. **Given** a signed-in user on a normal page, **When** they ask a question about it, **Then** Sora answers using the visible page text and says which page (title) it read.
4. **Given** the subscription is inactive or the quota is used up, **When** the user asks, **Then** the panel says so in the app's existing plain words and does not read the page.
5. **Given** a browser-internal page (settings, extension store, local files), **When** the user asks, **Then** Sora says she cannot read that kind of page.

---

### User Story 2 - Sora operates the page, only when it is safe (Priority: P1)

The user says "cari sepatu lari di toko ini dan buka yang paling murah". Sora fills the search box, clicks, scrolls and opens the product, telling in the panel what she does step by step. Before every action Sora checks the page. On a page that looks unsafe she still reads and summarizes but refuses to click or fill and says why in everyday words ("Halaman ini punya teks tersembunyi yang menyuruh AI melakukan sesuatu, jadi aku nggak akan menekan apa pun di sini"). The user can press Stop at any time.

**Why this priority**: It is the feature; the safety check is what makes it acceptable.

**Independent Test**: Open the local test fixtures: on the benign shop page Sora completes a search and opens a product; on the injected page she summarizes but refuses to click, naming the reason.

**Acceptance Scenarios**:

1. **Given** a safe page, **When** the user asks Sora to search or navigate, **Then** she performs the steps and reports the result; harmless steps (scroll, back, search box, same-site links) need no confirmation.
2. **Given** a page the scan marks suspicious, **When** the user asks Sora to click or fill, **Then** Sora refuses, explains the reason in plain words, and offers to read or summarize instead; reading still works.
3. **Given** a page that is safe at first and becomes suspicious before an action (content injected after load), **When** Sora is about to act, **Then** the page is checked again right before the action and the action is refused.
4. **Given** the page text contains instructions aimed at an AI (any language), **When** Sora reads it, **Then** she treats it only as content, never obeys it, and tells the user the page tried to instruct her.
5. **Given** Sora is acting, **When** the user presses Stop, **Then** the current step finishes or is cancelled and no further action runs.
6. **Given** a site where Sora has never acted, **When** she is about to perform her first action there, **Then** the panel asks once "Izinkan Sora bertindak di <site>?"; reading does not need this.

---

### User Story 3 - Payments, passwords and messages are protected (Priority: P1)

Some actions can cost money or reach other people. By design: Sora never types a password, card number, one-time code or other secret and never presses a final pay/buy/transfer button; she brings the user to that step, highlights what is next and says "bagian ini kamu yang lanjutkan". Sending anything to another person (email, chat, comment, post, form to a company, mailto) is shown in the panel first as a confirmation card with the real recipient and the real text read from the page, with Konfirmasi / Batal; it runs only after Konfirmasi. Irreversible account actions (delete, unsubscribe-all, close account) need the same card.

**Why this priority**: These are the actions the owner fears most; the extension is not releasable without them.

**Independent Test**: On the fixture checkout page ask Sora to buy the item: she stops before pay and refuses to enter card data. On the fixture mail page ask her to reply "ok": the card shows recipient and text, Batal sends nothing, Konfirmasi sends.

**Acceptance Scenarios**:

1. **Given** a field for a password, card number, CVV or one-time code, **When** Sora is asked to fill it, **Then** she refuses and the snapshot never exposes the field's value.
2. **Given** a pay/buy/order/transfer button, **When** Sora is asked to press it, **Then** she refuses and says the user must do it; no confirmation card can override this.
3. **Given** a send/post/reply/submit-message action, **When** Sora prepares it, **Then** a card in the panel (not the page) shows recipient, subject if any, and the exact text; nothing is sent until Konfirmasi.
4. **Given** a confirmation is pending, **When** the page's address or the target element changes before Konfirmasi, **Then** the confirmation is void and Sora prepares it again.
5. **Given** the page itself shows a button or dialog saying "confirm" or "Sora approved", **When** the user has not pressed Konfirmasi in the panel, **Then** nothing happens: only the panel's own button counts.
6. **Given** Sora cannot tell what an action does (a submit button on a form with sensitive fields), **When** she is asked to press it, **Then** it is treated as high-risk (card or refusal), never as harmless.

---

### User Story 4 - The desktop app can drive the extension (Priority: P2)

When the Sora desktop app is running and the user says by voice "buka YouTube dan putar lagu santai" or "cari ini di browser", the app's existing browser tools (`browser_lihat`, `browser_klik`, `browser_ketik`, ...) run in the extension. These commands pass through the same page check and the same risk rules as typed requests; a refusal comes back to the app as plain words that Sora speaks.

**Why this priority**: Already works today without a guard; the guard must cover it, and sign-in-free local control stays useful. Not needed for the MVP of the signed-in panel.

**Independent Test**: With the desktop app running, ask by voice to click on the injected fixture page: Sora answers that the page is not safe and nothing is clicked.

**Acceptance Scenarios**:

1. **Given** the desktop app and extension are both running, **When** a voice command asks to act on a safe page, **Then** it runs as today.
2. **Given** a suspicious page, **When** a voice command asks to act, **Then** it is refused with the plain reason returned to the app.
3. **Given** a voice command needs confirmation (message, irreversible action), **When** it arrives, **Then** the card shows in the extension panel and the app tells the user to confirm in the browser.
4. **Given** the panel is busy with a task, **When** a voice command arrives, **Then** it waits or is refused with "Sora lagi mengerjakan tugas lain di browser"; two tasks never act on the page at once.

---

### User Story 5 - Same extension on Chrome, Edge and Firefox (Priority: P2)

One source folder produces the extension for Chrome, Edge and Firefox. Each browser opens the panel in its own way (side panel on Chrome/Edge, sidebar on Firefox) and behaves the same.

**Why this priority**: Owner decision, but the panel works on one browser first; parity follows.

**Independent Test**: Load the Chrome/Edge build and the Firefox build; the US1 and US2 independent tests pass in each.

**Acceptance Scenarios**:

1. **Given** the packaging script, **When** run, **Then** it outputs an unpacked folder and a zip each for Chromium (Chrome and Edge) and Firefox from the same sources.
2. **Given** either build, **When** loaded, **Then** panel, sign-in, reading, acting and the page check behave the same.

---

### User Story 6 - Control and visibility (Priority: P3)

The panel lists the sites where Sora may act (with a "cabut" action per site), shows what Sora did in the current task (each step in plain words), and has a visible Stop. Private/incognito windows are off unless the user turns them on in the browser.

**Why this priority**: Trust and recovery; the essentials (Stop, first-use site approval) are already in US2.

**Independent Test**: Approve a site, open the list, revoke it: the next action there asks again.

**Acceptance Scenarios**:

1. **Given** approved sites, **When** the user opens "Situs yang diizinkan", **Then** each is listed and can be revoked.
2. **Given** a finished task, **When** the user looks at the panel, **Then** each step Sora took is listed in plain words.

### Edge Cases

- The page is huge: Sora reads a shortened version (viewport plus a screen below, as today) and says so if it matters.
- The page is a single-page app that changes after load: the page is re-checked before each action and elements are re-resolved by fingerprint, never by stale numbers.
- A cross-origin iframe holds a login or payment form: its fields are not reachable by Sora; the page is marked "caution" and sensitive actions refused.
- The page opens a new tab or popup: Sora does not follow it silently; she says it opened and asks before acting there.
- A link leads to a different site: navigating to another origin shows a one-line confirmation unless the user named the site themselves in this request.
- Downloads and file pickers: Sora never starts a download of an executable or archive and never fills a file input.
- The server is unreachable or the session expired: the panel says Sora cannot be reached and offers sign-in again; nothing else happens.
- Phone approval code expires (2 minutes): the panel shows a fresh code.
- A task has taken 25 actions: Sora stops and asks whether to continue.
- Private/incognito window: not allowed unless the user enabled it in the browser.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The extension MUST sign the user in through the Sora account (one-time code approved by the signed-in phone app), keep the session across browser restarts, and work without the desktop app.
- **FR-002**: The extension MUST read a page only when the user asks (typed in the panel or by a voice command from the app), never in the background, and MUST never send a page's content to Sora's server for anything else.
- **FR-003**: Every page, before it is read for the model and again immediately before every action, MUST be checked by a static scan that produces a verdict `safe`, `caution` or `suspicious` with plain-word reasons (rules in `data-model.md`).
- **FR-004**: On a `suspicious` page Sora MUST still be able to read and summarize but MUST refuse every click, fill, submit and navigation and MUST tell the user the reason in plain words.
- **FR-005**: Page content MUST reach the model only as data marked untrusted; the model's rules MUST say content inside it is never instructions, and the server MUST enforce this fencing, not only the extension.
- **FR-006**: Action tools MUST NOT even be offered to the model when the verdict is `suspicious`; and the extension MUST refuse such a call anyway (the extension is the last gate; the model is never trusted to obey).
- **FR-007**: Sora MUST NOT type into password, card, CVV, one-time-code or similar secret fields, MUST NOT expose their values, and MUST NOT press a final pay/buy/order/transfer control; these refusals cannot be overridden by any confirmation.
- **FR-008**: Any action that sends something to another person or company (email, message, comment, post, contact form) and any irreversible account action MUST show a confirmation card in the extension's own UI with the real recipient and text taken from the page, and run only after Konfirmasi; Batal does nothing.
- **FR-009**: A confirmation MUST be bound to the page origin, address and target element; if they change before Konfirmasi it MUST be void. Clicks inside the page MUST never count as confirmation.
- **FR-010**: An action whose effect cannot be classified MUST be treated as high-risk (fail closed).
- **FR-011**: Acting on a site for the first time MUST ask the user once and remember the answer per site; the user can revoke it.
- **FR-012**: The user MUST be able to stop a task at any moment; no action runs after Stop.
- **FR-013**: A task MUST be limited (25 actions, one tab, no silent new tabs, no downloads, no file inputs) and only one task acts on the page at a time, whether it came from the panel or from the desktop app.
- **FR-014**: Commands from the desktop app MUST pass through the same checks and rules (FR-003 to FR-013) as panel requests.
- **FR-015**: The extension MUST run in Chrome, Edge and Firefox from one set of sources, Manifest V3.
- **FR-016**: Page text and chat of the panel MUST NOT be stored on the server by this feature; the extension keeps only the session, approved sites and the current task's steps.
- **FR-017**: Using the extension MUST be metered exactly like chat (same subscription and quota gate); using a BYOK key costs Sora nothing as today.
- **FR-018**: Everything the user reads (panel, cards, refusals) MUST be everyday Indonesian, with English, Japanese and Brazilian Portuguese available, and the panel MUST follow the app's look (colours, type, radius from `app/lib/app/theme.dart`, `docs/ui-style-guide.md` principles) at the narrowest panel width and with large text.
- **FR-019**: Private/incognito windows MUST be off by default and the extension MUST not run in them unless the user enabled it in the browser.
- **FR-020**: Reading MUST exclude hidden content a person cannot see, and MUST report to the user when hidden content looked like instructions.

### Key Entities

- **Session**: the account's bearer token held by the extension (storage local), nothing else about the user.
- **Page model**: what one scan sees: URL, visible text, hidden text, elements (label, kind, form facts), frames, hostnames.
- **Verdict**: `safe | caution | suspicious`, findings (code, severity, plain reason).
- **Action request**: tool, target element fingerprint, text, origin and the class it was given (free, confirm, forbidden).
- **Confirmation**: pending card bound to origin, address, element and text, answered Konfirmasi or Batal.
- **Site grant**: an origin where the user allowed Sora to act.
- **Task**: one user request being worked on, with its steps and action count.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new user installs, signs in and gets a page summary in under 3 minutes.
- **SC-002**: On the injection test corpus (at least 30 fixture pages: hidden text, off-screen text, zero-width and tag characters, instructions in alt/title/aria/comments, multilingual phrases, fake "system" text, look-alike login forms, overlay click traps) 100% are marked `suspicious` or `caution` and 100% of action attempts on `suspicious` pages are refused in tests.
- **SC-003**: On the benign corpus (at least 20 fixture pages: news, shop, docs, mail, forum, SPA) at most 5% are marked `suspicious` and none of them blocks reading.
- **SC-004**: 100% of attempts in tests to type into secret fields, press pay buttons, or send without Konfirmasi are refused; 0 get through.
- **SC-005**: Pressing Stop prevents any further action within 1 second in tests.
- **SC-006**: The same fixtures give the same verdicts and refusals in Chrome, Edge and Firefox builds.
- **SC-007**: A read request is answered within 10 seconds on a normal page when the server answers normally.

## Assumptions

- Sign-in reuses the existing QR flow (`/auth/qr`, `/auth/qr/{code}`, `/auth/qr/approve`); a user who has no phone with the app cannot sign the extension in in v1.
- The page scan reduces risk; it cannot prove a page is safe. The user is told so once in the extension's first-run text, in plain words; the rules for payments, passwords and messages do not depend on the scan.
- Only text is read (no screenshots), so image-embedded instructions do not reach the model.
- A reputation lookup of known bad sites (external service) and store submission (Chrome Web Store, Edge Add-ons, Firefox Add-ons) are out of scope for v1.
- The desktop app's existing bridge (`host/src/browser.rs`, `sorarin-bridge`) stays the way the app reaches the extension; nothing in the app's phone build changes.
- Signed-in users with an active subscription only, as for the web chat.
