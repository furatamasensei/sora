---
description: "Task list for BYOK"
---

# Tasks: BYOK

**Input**: `specs/025-byok/`

## Phase 1: Server data and keys

- [x] T001 Add migration `server/database/migrations/2026_12_05_000001_byok.rs` (api_keys, api_key_routes, byok_usage)
- [x] T002 Provider catalog, sealing CRUD, model cache in `server/src/actions/byok.rs`
- [x] T003 `GET/POST/DELETE /keys`, `GET /keys/{provider}/models`, `PUT /keys/routes` in
  `server/src/http/handlers/keys.rs` and `server/src/routes/mod.rs` (inside the caller gate, outside the
  subscription gate)

## Phase 2: Adapters

- [x] T004 OpenAI-compatible build (JSON model rewrite, multipart model swap) and passthrough reply
- [x] T005 Anthropic Messages request/reply/SSE translation with tool calls and tool results
- [x] T006 Gemini generateContent request/reply/SSE translation with function calls
- [x] T007 Unit tests for catalog, sealing mask, every adapter round trip

## Phase 3: Proxy and gates

- [x] T008 Capability branch in `proxy::forward` before quota; BYOK forward records `byok_usage` and never `usage`
- [x] T009 `app_tier` unlocks paid features when the account has a chat route
- [x] T010 `/quota` reports Pro for a Free account whose chat is BYOK
- [x] T011 Automation runs resolve the chat route first and cost Sora nothing when it is BYOK

## Phase 4: App

- [x] T012 Repository + models + cubit with snapshot, prefetch, add/delete/route/models
- [x] T013 Page `/keys` with add sheet, key list, capability rows, delete confirmation, model picker
- [x] T014 Settings row, router, prefetch in `AppCubit`
- [x] T015 Strings in `app_{en,id,ja,pt}.arb` + `flutter gen-l10n`
- [x] T016 Widget and repository tests in `app/test/features/byok/`

## Phase 5: Verification

- [x] T017 `server/tests/byok_tests.rs`: key lifecycle, no-charge, model passthrough, tool round trip, feature unlock
- [ ] T018 Root runs: `cargo test -p app --lib byok::`, `cargo test --test byok_tests`, and
  `flutter test test/features/byok`; `flutter analyze` on the touched files
