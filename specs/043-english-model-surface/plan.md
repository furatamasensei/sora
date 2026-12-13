# Implementation Plan: English-only model surface

**Branch**: `feat/043-english-model-surface` (sora) + `feat/043-english-model-surface` (sorarin) | **Date**: 2026-12-14 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/043-english-model-surface/spec.md`

## Summary

Every text the chat model reads becomes English: the system prompts (phone, desktop, web, browser extension, automations), the chat formatting rules, the per-turn context lines, the helper prompts (title, memory picker, memory tidy, summary), every tool name, tool description, parameter name and description, and every fixed text a tool returns. The reply-language rule (already on branch `fix/reply-in-user-language`, c0e5d86) moves into the English prompt. The server's fixed owner-facing lines (plan cards, plan results) gain Japanese and Portuguese and follow the talk's language. Old clients keep working through one legacy-name table on the server: older apps' device tools are offered as they come, and an older browser extension is served its old tool names.

## Technical Context

**Language/Version**: Rust 2024 (server, laravel-rust 0.2), Dart 3 / Flutter (app), JavaScript (browser extension, MV3)

**Primary Dependencies**: OpenRouter chat completions (default `anthropic/claude-haiku-5.5`), no new dependency (Gemini Live voice is removed by spec 044, so its prompt and tools are not rewritten here)

**Storage**: N/A for the rename itself; stored data (notes, to-dos, memories, sessions, automations) holds the owner's words and no tool names, so nothing migrates (research R4)

**Testing**: `cargo test -p sorarin-server` (affected unit tests + `web_chat_tests`, `TEST_DATABASE_URL` to the local `sorarin-testdb`), `flutter test` on affected files, `node --test` for `extension/`, one paid language probe (research R6)

**Target Platform**: Azure Container Apps (server, no deploy in this feature), Android phone, Windows/macOS desktop, web, Chrome extension

**Project Type**: mobile/desktop app + web service + browser extension

**Performance Goals**: no change; prompt length within ±10 % of today (cache breakpoints unchanged)

**Constraints**: no live deploy (owner, 2026-12-14); one shared change to the `/chat` and `/browser/turn` contracts (constitution IV); user-visible strings unchanged (FR-008)

**Scale/Scope**: ~30 server tools, 17 device tools (8 phone, 3 camera/screen, 6 browser), ~108 description fields, ~10 prompts

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Check | Status |
|---|---|---|
| I. Evidence before conclusions | The cause (mixed-language instructions) is backed by the 2026-12-13 log (Japanese in → English out with "The app is set to English" instruction) and the probe of 5 languages with an English rule (5/5 correct). SC-001 re-measures with 20 messages before merge. | Pass |
| II. Smallest complete change | Rename in place; one legacy table on the server instead of version branches per caller; no new abstraction. Reaches every caller: server tools, prompts, tests, app device tools, app name checks, extension. | Pass |
| III. Owner's privacy | No change to what leaves the device or to the voice check. | Pass |
| IV. One codebase, every device | The device-tool contract changes in server, app (phone, desktop, web) and extension in the same feature; legacy table keeps old clients working. | Pass |
| V. Plain words in the user's language (4.0.0) | Model-facing text English; user-facing strings unchanged; plan lines gain ja/pt (FR-009). | Pass |

Post-design re-check: Pass (no new principle bent).

## Project Structure

### Documentation (this feature)

```text
specs/043-english-model-surface/
├── plan.md
├── research.md
├── data-model.md        # the rename table (tools, parameters)
├── quickstart.md
├── contracts/
│   ├── device-tools.md  # /chat device_tools + device_call, legacy names
│   └── browser-turn.md  # /browser/turn tools, legacy names
└── tasks.md             # /speckit-tasks
```

### Source Code

```text
~/dev/sorarin/server/src/
├── services/agent.rs              # tools(), tool_turn dispatch, END_TALK, plan texts, title/memory/tidy/compact prompts, web prompt
├── services/tools/*.rs            # each tool: name const, description, params, result/error texts
├── services/tools/prompt.rs       # phone/desktop prompt, app_context lines
├── services/tools/rich_ui.rs      # chat formatting rules
├── services/tools/google.rs       # Google tools + prompt_line
├── services/tools/connectors.rs   # plugin prompt_line (plugin tool names c_* unchanged)
├── services/tools/slash.rs        # slash command -> tool (user words stay, tool names updated)
├── services/tools/check.rs        # en/id fixed lines -> four languages
├── http/handlers/chat.rs          # time/location/summary lines, activity(), language rule, legacy device names
├── http/handlers/browser.rs       # extension prompt + tools, legacy names for old extensions
└── tests/*.rs                     # tool names in fixtures

~/dev/sora/
├── app/lib/features/assistant/phone_tools/tools/*.dart   # 8 phone tools: name, description, params, results
├── app/lib/features/desktop/desktop_tools.dart           # camera/screen tools
├── app/lib/features/desktop/browser_tools.dart           # desktop browser tools
├── app/lib/features/*/data/*_repository.dart              # name checks on tool events (research R3)
├── app/test/**                                            # affected tests
└── extension/src/task.js (+ tests)                        # tool -> command map, contract marker
```

**Structure Decision**: two repositories, one feature. Server work on a new sorarin branch `feat/043-english-model-surface` cut from `fix/reply-in-user-language` (keeps the language rule commits); app and extension work on sora `feat/043-english-model-surface`. Both merge together.

## Complexity Tracking

None.
