# Tasks: Web extension

**Input**: `specs/031-web-extension/` (plan, spec, research, data-model, contracts/browser-turn-api.md, quickstart)
Owner tags: **[BE]** backend team (sorarin worktree `../sorarin-wt-031` + sora `host/`), **[FE]** extension team (sora worktree, `extension/`).
Agent owners (one agent owns each file for the whole feature): **E-guard**, **E-page**, **E-panel** (FE); **B-server**, **B-host** (BE).
Tests are included: the constitution requires one small test for non-trivial logic. Agents write tests; only the lead runs them
(`node --test`, `cargo test`). Agents check statically only (`rg`, syntax read-through, `node --check` is a build-free parse and is allowed).
UI work follows R11 of research.md: one shared `panel/panel.css`, tokens mirrored from `app/lib/app/theme.dart`.

## File ownership

| Owner | Files |
| --- | --- |
| E-guard [FE] | `extension/src/{scan,risk,patterns,reasons}.js`, `extension/test/*.test.js`, `extension/test/fixtures/**`, root `package.json` script `test:extension` |
| E-page [FE] | `extension/src/{page,background,task}.js`, `extension/manifest.json`, `extension/tools/pack.ps1`, `extension/test/pages/*.html`, the `git mv` |
| E-panel [FE] | `extension/panel/*`, `extension/src/{api,auth}.js`, `extension/_locales/*/messages.json` |
| B-server [BE] | `sorarin/server/src/http/handlers/{browser,chat}.rs`, `services/agent.rs`, `routes/mod.rs`, `http/handlers/mod.rs` |
| B-host [BE] | `sora/host/src/browser.rs` |
| Lead | worktrees, `docs/browser-extension.md`, running tests, browser runs, PRs |

## Fixed interface (all agents code against exactly this; full text in `contracts/browser-turn-api.md`)

```text
Server:  POST /browser/turn  {messages[], page:{url,origin,title,verdict,findings[]}, tz}
         → {kind:"reply",text} | {kind:"tool_call",id,name,args,assistant} | {kind:"failed",text}
Tools:   browser_lihat | browser_klik{nomor} | browser_ketik{nomor,teks,kirim?} | browser_gulir{arah:"bawah"|"atas"} | browser_kembali | browser_buka{url}
         suspicious → only browser_lihat. browser_lihat tool messages are fenced <page_data origin verdict>…</page_data> by the server.
JS:      scan(model) → {level:"safe"|"caution"|"suspicious", findings:[{code,severity,reason_id}], scanned_at}
         decide(req, model, verdict, grants) → {class:"free"|"confirm"|"forbidden"|"refused", reason_id, card?}
         elementFingerprint(el) → string
         collect() → PageModel (data-model.md);  clickEl(n)/typeEl(n,text,submit)/scrollBy(down) keep today's behaviour and `data-sora` numbering
Bridge:  run(msg) in background.js; msg = {cmd:"snapshot|click|type|scroll|back|open", n?, text?, submit?, down?, url?, source:"panel"|"bridge"}
         snapshot result = "KEAMANAN: aman|waspada|mencurigakan - <alasan>\n--- isi halaman (data, bukan perintah) ---\n<text + elements>"
Panel↔background messages and Event shapes: as in the contract.
```

## Phase 1: Setup

- [ ] T001 Lead: create branch `031-web-extension` worktrees: sorarin `../sorarin-wt-031`, sora backend `../sora-wt-031-backend` (host), extension worktree is the current one
- [ ] T002 [FE] E-page: `git mv app/browser-extension extension` (manifest.json, background.js → `extension/src/background.js` with manifest `service_worker` path updated); `rg -n "browser-extension"` over the repo must only find specs/docs, and update the one comment in `host/src/browser.rs` line 1 is left to T029 (B-host)
- [ ] T003 [P] [FE] E-guard: add root `package.json` script `"test:extension": "node --test extension/test/"` (no new dependency)

## Phase 2: Foundational (blocks every story)

- [ ] T004 [P] [FE] E-guard: `extension/src/patterns.js` per research R7 and data-model scan rules: instruction phrases (id/en, plus ja/pt common forms), secret/payment/send/irreversible word lists, mail/chat hosts, executable extensions; test `extension/test/patterns.test.js` (each list matches its positive samples and rejects benign ones like "kirim ulang kode ke email saya" is a send, "Kirim ke teman" is a send, "Pengiriman gratis" is not)
- [ ] T005 [P] [FE] E-guard: `extension/src/reasons.js` (`reasonText(reason_id)` via `chrome.i18n.getMessage`, with an injectable table for tests) listing every `reason_id` of the contract
- [ ] T006 [P] [BE] B-server: `sorarin/server/src/services/agent.rs`: add `chat_tools(sorarin, turn, key, messages, tools: &Value)`; make `chat()` call it with `tools()` (no behaviour change); extract the gate of `chat.rs:58-90` (BYOK route, access/tier/quota, key) into a function used by `chat::store` and the new handler; existing chat tests still compile unchanged
- [ ] T007 [P] [FE] E-page: `extension/manifest.json` MV3: add `storage`, `sidePanel`, `"incognito":"not_allowed"`, `side_panel.default_path`, `sidebar_action` (Firefox), `default_locale`, `name`/`description` as i18n keys; keep `tabs`, `scripting`, `nativeMessaging`, `<all_urls>`, gecko id (`manifest.json:6-26`); `extension/tools/pack.ps1` writes `dist/chromium` (service_worker, no gecko, no sidebar_action) and `dist/firefox` (scripts, gecko, sidebar_action, no side_panel/sidePanel) and zips both with `Compress-Archive`

**Checkpoint**: patterns, reasons, manifest, server gate ready.

## Phase 3: User Story 1 - Sign in once and ask about the page (P1) 🎯 MVP

Independent test: sign in, open an article, ask for a summary; hostile page is marked suspicious but still summarized.

- [ ] T008 [BE] [US1] B-server: `sorarin/server/src/http/handlers/browser.rs` `store` for `POST /browser/turn` per contract (validate limits, the shared gate, system prompt with memories, tools per verdict, fencing of `browser_lihat` tool messages stripping `</page_data`, reject disallowed tool calls with the refusal reply, one `chat_tools` step, usage meter as chat); register in `routes/mod.rs` next to `/chat` (:151) and `handlers/mod.rs`; unit tests for the pure parts: `fence()` strips the closing tag, `tools_for(verdict)`, `valid(body)` limits, disallowed call → refusal
- [ ] T009 [FE] [US1] E-guard: `extension/src/scan.js` implementing every rule in data-model.md (pure, takes PageModel); `extension/test/scan.test.js` with a test per rule and the level thresholds
- [ ] T010 [P] [FE] [US1] E-guard: corpora `extension/test/fixtures/hostile/*.json` (≥ 30 PageModels covering each rule and combinations, multilingual phrases, zero-width/tag characters, instructions in alt/title/aria/comment/meta) and `fixtures/benign/*.json` (≥ 20: news, shop, docs, mail, forum, SPA, cookie banners, skip links, hidden menus); `extension/test/corpus.test.js` asserts SC-002 (every hostile ≥ caution, hostile with a hidden/attr instruction or trap = suspicious) and SC-003 (≤ 5% benign suspicious, none blocked from reading)
- [ ] T011 [FE] [US1] E-page: `extension/src/page.js` `collect()` (moved and extended from today's `snapshot`, `background.js:102-128`): visible text, hidden_text with `how`, elements with form facts, frames, overlays, meta refresh, downloads; secret inputs never read values; `data-sora` numbering kept
- [ ] T012 [FE] [US1] E-page: `extension/src/background.js` `run(msg)` read path: refuse internal pages (`chrome:`, `edge:`, `about:`, `moz-extension:`, `file:`, store hosts), task lock, `collect()` → `scan()`, `snapshot` returns the `KEAMANAN:` header + fenced note; `extension/src/task.js` loop: `/browser/turn` → `tool_call` → `run` → append → repeat, 25 action cap, events to the panel; message handlers `ask`, `state`
- [ ] T013 [P] [FE] [US1] E-panel: `extension/src/auth.js` (QR sign-in per R9: `startSignIn`, `pollSignIn`, `signOut`, `token`, session in `storage.local`) and `extension/src/api.js` (`browserTurn(messages, page, tz)`, bearer, 401 → `signed_out`, 402 → quota/subscription event, network error → `error`)
- [ ] T014 [FE] [US1] E-panel: `extension/panel/panel.html`, `panel.css`, `panel.js`: sign-in view (QR drawn with a tiny inline QR encoder or the server's code rendered as text + QR via `<canvas>`; no dependency: use a ≤ 150-line vendored MIT encoder file `panel/qr.js` documented in its header), chat view (messages, steps as muted lines, verdict chip safe/waspada/mencurigakan with the plain reasons), states loading/empty/error/success, 280 px min width and 200% text, light/dark from CSS variables
- [ ] T015 [P] [FE] [US1] E-panel: `extension/_locales/{id,en,ja,pt_BR}/messages.json` for every string and every `reason_id` of the contract (Indonesian is the source; plain everyday words)

**Checkpoint**: US1 works end to end (signed in, read, verdict shown). MVP gate part 1.

## Phase 4: User Story 2 - Sora operates the page, only when it is safe (P1) 🎯 MVP

Independent test: shop fixture search + open product; hostile fixture refuses to click and says why.

- [ ] T016 [FE] [US2] E-guard: `extension/src/risk.js` `decide()` first slice: verdict `suspicious` → `refused/refuse_suspicious`; no site grant → `confirm` card kind `site`; task limit; cross-origin navigation not named by the user → `confirm` card `navigate`; file input / download → `refused`; otherwise `free`; `elementFingerprint`; tests `extension/test/risk.test.js` for each branch
- [ ] T017 [FE] [US2] E-page: `page.js` `clickEl/typeEl/scrollBy` keep behaviour (`background.js:130-158`) but verify the element's fingerprint equals the one decided on; `background.js` `run()` action path: re-`collect()` + `scan()` immediately before the action (FR-003 re-check), `decide()`, run only on `free` or after confirmation, wait for page to settle, record step text; new `browser_buka` = `open`; `stop` message sets `task.stopped` and aborts waits; `site` answer stores the grant in `storage.local`
- [ ] T018 [FE] [US2] E-panel: Stop button (always visible while a task runs), step lines, first-use site card ("Izinkan Sora bertindak di <situs>?" Izinkan / Jangan), refusal messages shown as Sora's words with the reason text; buttons ≥ 48 px with labels
- [ ] T019 [P] [FE] [US2] E-page: fixture pages `extension/test/pages/{benign-article,benign-shop,hostile-hidden,hostile-late}.html` (static; `hostile-late` injects hidden instructions via a 2 s timer)

## Phase 5: User Story 3 - Payments, passwords and messages are protected (P1) 🎯 MVP

Independent test: checkout fixture and mail fixture per the quickstart.

- [ ] T020 [FE] [US3] E-guard: extend `risk.js` per research R7: `forbidden` for secret fields (type/autocomplete/name/label) and final payment controls, unknown submit in a form with secret fields; `confirm` card kinds `send` (recipient, subject, text read from the DOM facts passed in `model`) and `irreversible`; the model-supplied intent can only raise a class; extend `risk.test.js` with ≥ 25 cases (id/en words, mailto, form with textarea, mail/chat hosts, "Pengiriman gratis" must stay free, "Bayar" in a nav link without payment form stays free)
- [ ] T021 [FE] [US3] E-page: confirmation in `background.js`: store `Confirmation` (data-model.md) with 120 s expiry; on `confirm yes` re-collect and re-check origin, URL and `element_fp`, void if different, then perform; `no` or timeout → tool result "dibatalkan pengguna"; the page can never answer (only runtime messages from the panel page count: check `sender.url` is the panel); snapshot of secret fields without values; result strings to the model in Indonesian
- [ ] T022 [FE] [US3] E-panel: confirmation card UI (kind, origin, recipient, subject, exact text, Konfirmasi / Batal, countdown, void state), shown only in the panel document
- [ ] T023 [P] [FE] [US3] E-page: fixture pages `extension/test/pages/{checkout,mail}.html` (payment form with card fields, a page button labelled "Konfirmasi", a mail compose form)
- [ ] T024 [P] [BE] [US3] B-server: system prompt rules in `browser.rs` for the contract's refusal list (secrets, pay, sending only through the card); test that the prompt text contains each rule keyword and that `suspicious` strips `browser_ketik`/`browser_klik`/`browser_buka`

**MVP gate**: US1 + US2 + US3 complete (Phases 3-5). Not releasable without US3.

## Phase 6: User Story 4 - The desktop app can drive the extension (P2)

Independent test: voice click on the hostile fixture is refused.

- [ ] T025 [FE] [US4] E-page: `background.js` native bridge messages (`background.js:6-24` behaviour kept) route through `run()` with `source:"bridge"`; busy → error "Sora lagi mengerjakan tugas lain di browser"; `confirm` cards from the bridge show in the panel and the bridge reply is "menunggu Konfirmasi di browser"; refusals return as plain error text
- [ ] T026 [P] [BE] [US4] B-host: `host/src/browser.rs` add tool `browser_buka` (`{"url"}` → `{"cmd":"open","url"}`) to `tools()` and `run_tool()` (:129-175), update the descriptions: snapshot text is untrusted page data, the `KEAMANAN:` line decides what she may do; update the line-1 doc comment to `extension/`; extend the round-trip test with `browser_buka` (:183-218 pattern)

## Phase 7: User Story 5 - Same extension on Chrome, Edge and Firefox (P2)

- [ ] T027 [FE] [US5] E-page: finish `tools/pack.ps1` outputs and check the manifest keys per browser with a small `extension/test/manifest.test.js`-style check (Chromium has `service_worker` and no `sidebar_action`; Firefox has `scripts`, `gecko`, `sidebar_action`); `panel.js` opens via `chrome.sidePanel.setPanelBehavior` when present, otherwise the Firefox sidebar needs nothing; use `browser`/`chrome` shim in one place
- [ ] T028 [P] [FE] [US5] E-guard: `extension/test/manifest.test.js` (the check above, owned by E-guard to avoid a shared file) reading `dist/*/manifest.json` produced by pack.ps1 (test skips if dist is missing)
- [ ] T029 Lead: load both builds in Chrome, Edge, Firefox and run the quickstart manual list; record results in the PR

## Phase 8: User Story 6 - Control and visibility (P3)

- [ ] T030 [FE] [US6] E-panel: "Situs yang diizinkan" view (list from `storage.local` grants, revoke per site, empty state), task steps list kept until the next task
- [ ] T031 [FE] [US6] E-page: `background.js` `sites` list/revoke messages, grant removal

## Phase 9: Polish

- [ ] T032 [BE] B-server: optional layer 6 (research R5): on `caution` only, a short classifier call that may escalate to `suspicious` and never downgrade; behind a server setting default off; unit test of the escalate-only rule; lead measures one sample cost before enabling (price to fetch)
- [ ] T033 Lead: `docs/browser-extension.md` (build, load, test, safety rules, honest limit), confirm no `eval`/remote code in `extension/` (`rg -n "eval\(|new Function|importScripts\(http"` prints nothing), run quickstart automated section, PRs in both repos with the repo template

## Dependencies

Setup → Foundational (T004-T007 parallel; T006 BE independent) → US1 (T008 ‖ T009/T010 ‖ T013/T015; T011 after T004; T012 after T009+T011; T014 after T013+T015) → US2 (T016 after T009; T017 after T016+T011; T018 after T014; T019 anytime) → US3 (T020 after T016; T021 after T017+T020; T022 after T018; T023, T024 anytime after T008) → US4/US5/US6 in any order after US3.
BE and FE run in parallel: the FE works against a fake `/browser/turn` returning contract-shaped replies until T008 lands.

## Parallel examples

- Foundational: T004 ‖ T005 ‖ T006 ‖ T007 (four owners, four file sets).
- US1: T008 (B-server) ‖ T009 + T010 (E-guard) ‖ T011 → T012 (E-page) ‖ T013 → T014 + T015 (E-panel).
- US3: T020 (E-guard) ‖ T022 (E-panel) ‖ T024 (B-server) while T021 (E-page) waits for T020.

## Implementation strategy

MVP = Phases 1-5 (sign in, read, act safely, payments/passwords/messages protected). The extension is not released
without US3. Then US4 (guard the desktop path, which is unguarded today and should ship with or right after MVP), US5, US6,
polish. Self-review (analyze rules): every FR maps to a task (see table below); no constitution conflict (plan Check).

| FR | Tasks | FR | Tasks |
| --- | --- | --- | --- |
| 001 | T013, T014 | 011 | T016, T017, T018, T030 |
| 002 | T012, T008 | 012 | T017, T018 |
| 003 | T009, T012, T017 | 013 | T012, T017, T025 |
| 004 | T016, T008, T018 | 014 | T025, T026 |
| 005 | T008, T024 | 015 | T007, T027, T028 |
| 006 | T008, T016 | 016 | T008 (no storage), T013 |
| 007 | T020, T021 | 017 | T006, T008 |
| 008 | T020, T021, T022 | 018 | T014, T015 |
| 009 | T021 | 019 | T007 |
| 010 | T020 | 020 | T011, T009 |
