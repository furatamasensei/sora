# Implementation Plan: Sora Code

**Branch**: `033-sora-code` (sora + sorarin worktrees) | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

## Summary

The coding agent is the OpenCode CLI run on the user's computer as a sidecar; it is configured to use Sorarin's server
as its only model provider. The server adds a metered, OpenAI-compatible `/code/v1` surface: it checks the plan and the
per-user Sora Code allowance, applies the model list and markups from configuration, relays to a switchable supplier
(direct per-token via OpenRouter, or pooled OpenCode Go subscription keys) and charges the cost. A new small Rust crate
`code/` (`sora-code`, binary `sora`) signs the terminal in through the existing phone QR approval and launches the
agent. MVP = that CLI + the server surface. The desktop panel, phone-to-desktop tasks and IDE launchers are later
phases on the same engine. The ToS blocker (research R1) is contained by the supplier switch.

## Technical Context

**Language/Version**: Rust stable (server, `core`, `code/`), edition 2024 for new crate like `host`; Dart/Flutter for the
panel and phone screens (phase 2+); TypeScript (VS Code) and Kotlin (JetBrains) for phase 4.

**Primary Dependencies**: server: `laravel-rust` (HTTP, queue job `RecordAiUsage`, records), existing `Tiers`,
`play::access`; crate `code/`: `serde_json`, `ureq` (rustls only), `sora-core`; engine: OpenCode CLI (external, pinned release).

**Storage**: server Postgres: reuse the `usage` table with `sub = "code:<sub>"` (research R3); computer registry as a
sealed blob (`records::set_blob`, kind `code_computers`); pool assignment as a sealed blob (kind `code_pool`); phase 3
jobs as sealed blobs with expiry. Client: token file in the user config dir (owner-only), project registry file on the
desktop (phase 3).

**Testing**: server `cargo test` unit tests for cost, budget, markup, closed-by-default, key pick, SSE usage parsing, gate
order, refusal bodies; handler tests with a fake upstream; crate `code/` unit tests (config JSON exactness, QR login
poll states, token file permissions); Flutter widget tests (phone 360x740 + desktop 1280x800, text 1.6) in phase 2.
Agents only write tests; the lead runs them once at the PR gate.

**Target Platform**: Linux server (sorarin); Windows/macOS/Linux desktops for the CLI; phone and desktop app for later phases.

**Performance Goals**: added relay latency under 100 ms to first byte over the supplier's own; streaming passes through
chunk by chunk (as `proxy.rs` does); `sora code` starts the agent within 2 s when signed in.

**Constraints**: no openssl/native-tls (hakari check); no provider key in any client artifact; no prompt or reply
text stored or logged by the server; every number (price, markup, allowance) is configuration; closed by default.

**Scale/Scope**: one allowance per user per period; model list ≤ 8; key pool ≤ 50 keys (config).

## Constitution Check

- I Evidence: supplier ids, prices and the OpenCode config-injection method are proven by a spike and ONE real sample
  before they are relied on (tasks T002, T003). PASS.
- II Smallest change: no new agent (OpenCode sidecar), no new auth (QR login), no new usage table (prefixed `sub`),
  no new job type (`RecordAiUsage`), no new tier logic (`Tiers::multiplier`, `play::*`). PASS.
- III Privacy: keys never leave the server; server stores no prompt text; the first sign-in screen tells which
  supplier handles the text. PASS. The CLI runs the user's code locally; only the model text crosses the server.
- IV One codebase: the `code/` lib is shared by the CLI and the desktop app actor; phone-to-desktop reuses the plan
  gate in `core`. PASS.
- V Plain Indonesian: every CLI/server message is plain Indonesian (contract); the OpenCode TUI's own strings remain
  English (bend: it is the third-party engine's UI, and the audience of the CLI/IDE is developers). The panel and phone
  screens are fully localized.

Re-check after design: unchanged, PASS with the one bend above.

## Project Structure

### Documentation

```text
specs/033-sora-code/
├── plan.md  research.md  data-model.md  quickstart.md
├── contracts/code-api.md  contracts/cli.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code

```text
sorarin/server/src/
├── actions/code.rs               # A1: CodeModel, cost/markup, budget, refusal bodies, key pick, usage SSE parser (pure)
├── services/code.rs              # A2: CodeSettings singleton parsed from CodeEnv (closed when unset)
├── config/services.rs            # A2: CodeEnv section (env names in data-model.md)
├── http/handlers/code.rs         # A3: /code/v1/models, /code/v1/chat/completions, /code/usage, /code/computers
├── routes/mod.rs                 # A3: route registration (one group)
└── actions/mod.rs, services/mod.rs, http/handlers/mod.rs   # A2: `pub mod code;` lines only

sora/code/                        # A4: new workspace crate sora-code (lib + bin `sora`)
├── Cargo.toml  src/lib.rs  src/main.rs
├── src/login.rs                  # QR sign-in poll, token + computer id file
├── src/config.rs                 # builds the OpenCode config JSON (contracts/cli.md)
├── src/sidecar.rs                # find/install pinned opencode, spawn TUI / run
├── src/serve.rs                  # phase 2: opencode serve + local HTTP client
└── src/jobs.rs                   # phase 3: long-poll job runner

sora/app/native/hub/src/actors/code.rs + signals/code.rs     # phase 2 desktop actor
sora/core/src/code_task.rs (+ wiring in tools.rs, agent.rs, integrations.rs)   # phase 3 phone tool
sora/app/lib/features/code/{data,bloc,view,widgets}/         # phase 2-3 Flutter
sora/ide/vscode/, sora/ide/jetbrains/                          # phase 4
```

**Structure Decision**: server owns access, metering and the supplier; `code/` owns the local agent lifecycle; app and
IDE only start or show it. Worktrees: sorarin `../sorarin-wt-033`, sora `../sora-wt-033-sora-code` (this one) for
the crate and `core`; a second sora worktree `../sora-wt-033-frontend` for Flutter work from phase 2.

## Phases and MVP

| Phase | Delivers | Surfaces |
|---|---|---|
| 1 MVP | CLI `sora code`, QR sign-in, computer registry, metering, markups, supplier switch | terminal |
| 2 | desktop panel, quota bar, model picker, computers list on the phone | desktop app, phone (list) |
| 3 | phone voice/text → desktop task through a confirmed plan | phone → desktop |
| 4 | VS Code and JetBrains launchers | IDEs |

MVP surface = the CLI: it is the engine's native surface (zero UI work, no Flutter), it exercises everything that is
risky (metering, supplier switch, sign-in) and every later surface wraps it.

## Teams (MVP = 4 backend agents, no frontend)

- A1 `actions/code.rs` (sorarin). A2 `config/services.rs`, `services/code.rs`, three `mod.rs` lines (sorarin).
  A3 `http/handlers/code.rs`, `routes/mod.rs` (sorarin). A4 `code/` crate (sora). Frontend team starts in phase 2:
  F-data, F-ui, F-l10n (+ B-hub for the actor). One file, one owner; interfaces fixed in tasks.md.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|---|---|---|
| New crate `code/` | the CLI must not link whisper/ort/cpal (`host/`) and must be shared with the desktop actor | putting it in `host/` forces an audio/ML build for a terminal tool; putting it in `core/` ships it to Android |
| Two supplier backends | the ToS blocker (R1) may forbid pooled keys | one backend leaves no way out if the terms forbid it |
| Computer registry | sessions are stateless tokens, so a computer cannot be revoked without server state (FR-013) | relying on 30-day expiry leaves a lost laptop with live access |
