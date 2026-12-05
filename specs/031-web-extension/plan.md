# Implementation Plan: Web extension

**Branch**: `031-web-extension` | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

**Input**: `specs/031-web-extension/spec.md`; recon in [research.md](research.md).

## Summary

Grow the existing desktop-only extension (`app/browser-extension`) into `extension/`: a Manifest V3 extension for
Chrome, Edge and Firefox with a side panel chat signed in through the Sora account (reusing the QR sign-in), and a new
stateless `POST /browser/turn` on the Sorarin server that does one model step per request. The extension runs the
actions. Safety lives in the extension as the final gate (static page scan, fail-closed action classification, trusted
confirmation card) and in the server (fenced page content, withheld tools on suspicious pages). The desktop bridge keeps
working and passes through the same gate. No new dependencies, no bundler.

## Technical Context

**Language/Version**: JavaScript ES modules (browser extension, Node 20+ for `node --test`); Rust (sorarin server, `host`).
**Primary Dependencies**: none new. Server: laravel-rust, existing `agent::chat`, `byok`, `play`, `records`. Extension: browser APIs only.
**Storage**: extension `storage.local` (session, site grants); server: nothing new.
**Testing**: `node --test extension/test/` (scan, risk, patterns, fence-free pure code, fixture corpora); server `cargo test -p server --lib browser::` (handler pure functions); host `cargo test -p sora-host --lib browser::` unchanged tests plus the new tool.
**Target Platform**: Chrome, Edge (Chromium build), Firefox >= 128 (MV3).
**Project Type**: browser extension + server endpoint.
**Performance Goals**: read answered < 10 s (SC-007); scan < 100 ms on a 20k-char page; Stop within 1 s (SC-005).
**Constraints**: no remote code in the extension (store rules); no `eval`; strict CSP default; page text never stored server-side; one task at a time; 25 actions per task.
**Scale/Scope**: ~10 extension source files, one server handler, ~80 fixtures.

## Constitution Check

- I Evidence: safety claims are measured on corpora (SC-002/003) and the quickstart run; done = tests + manual run on the three browsers. PASS.
- II Smallest change: reuses QR sign-in, `/chat` gate, `agent::chat`, the desktop bridge and tool names, the existing in-page snapshot; no bundler or dependency. PASS.
- III Privacy: no provider key in the extension; page text only on request, never stored; secret field values never read; incognito off. PASS.
- IV One codebase: the guard is one JS module used by both entry points (panel and bridge); the hub keeps its Rust tool names. The three browsers share one source. Bend noted: the guard is JS, not the shared Rust `core`, because it must run inside the browser; the Rust side only fences and withholds tools. PASS with note.
- V Plain Indonesian: refusals, cards and errors in everyday words via i18n keys (`reason_id`), never codes; users never do technical steps (sign-in = scan a QR with the phone they have). Bend noted: loading an unpacked extension is a developer step until the stores list it (out of scope). PASS with note.

Re-check after design: unchanged.

## Project Structure

### Documentation (this feature)
```text
specs/031-web-extension/
├── spec.md plan.md research.md data-model.md quickstart.md tasks.md
├── contracts/browser-turn-api.md
└── checklists/requirements.md
```

### Source Code
```text
sora/extension/                      # git mv from app/browser-extension (manifest.json, background.js move)
├── manifest.json                    # MV3, per-browser keys stripped by tools/pack.ps1
├── _locales/{id,en,ja,pt_BR}/messages.json
├── src/
│   ├── background.js                # worker: bridge port, task loop, run() choke point, locks, messages to panel
│   ├── page.js                      # injected: collect(), clickEl, typeEl, scrollBy (from today's snapshot/click/type)
│   ├── scan.js  risk.js  patterns.js  reasons.js     # pure, no DOM
│   ├── api.js                       # fetch to server: /browser/turn, /auth/qr*
│   ├── auth.js                      # QR sign-in, session storage
│   └── task.js                      # loop: turn → tool_call → run → turn; limits; stop
├── panel/{panel.html, panel.css(theme.css), panel.js}
├── tools/pack.ps1
├── test/{scan,risk,patterns}.test.js, test/fixtures/{hostile,benign}/*.json, test/pages/*.html
└── README.md is NOT created (docs live in docs/)
sorarin/server/src/
├── http/handlers/browser.rs         # POST /browser/turn
├── services/agent.rs                # + chat_tools(): chat() with a given tools value; chat() delegates
├── http/handlers/chat.rs            # gate extracted to a shared fn used by both
└── routes/mod.rs                    # route next to /chat
sora/host/src/browser.rs             # + browser_buka tool, description line
sora/docs/browser-extension.md       # short doc: build, load, test, safety rules (replaces nothing)
```

**Structure Decision**: one top-level folder for the extension; pure safety modules separate from browser APIs so
they are unit-tested in Node; the server handler mirrors `chat.rs` and reuses its gate by extraction.

## Teams (file ownership; no file has two owners)

- **Backend team [BE]** (worktrees `../sorarin-wt-031`, `../sora-wt-031-backend`): B-server (`browser.rs` handler,
  `agent.rs` chat_tools, gate extraction in `chat.rs`, route, tests), B-host (`host/src/browser.rs` tool + test).
- **Extension team [FE]** (worktree `../sora-wt-031-web-extension`): E-guard (`scan.js`, `risk.js`, `patterns.js`,
  `reasons.js`, corpora, tests), E-page (`page.js`, `background.js`, `task.js`, `manifest.json`, `tools/pack.ps1`),
  E-panel (`panel/*`, `api.js`, `auth.js`, `_locales`).
Interfaces are fixed in `contracts/browser-turn-api.md`; E-panel and E-page build against the fixed message shapes and a
fake server; B-server builds against the contract.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| A second place enforces the safety rules (extension and server) | the extension is the only part that touches the page; the server must still never trust a client to withhold tools | server-only checks cannot see the page; extension-only checks leave the model with full tools on a hostile page |
| Plain JS panel, not Flutter | an extension page cannot host the Flutter app small and fast; reuse is at the design-token level | Flutter web embed in a side panel: large bundle, CSP and store problems |
