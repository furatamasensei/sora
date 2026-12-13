# Tasks: English-only model surface

**Input**: Design documents from `specs/043-english-model-surface/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: included: the spec's success criteria (SC-002, SC-003, SC-006) and quickstart.md name the checks.

**Paths**: `server/` = `~/dev/sorarin/server/`; `app/` and `extension/` = `~/dev/sora/`.

**Rule for every rewrite task**: model-facing text only (names, descriptions, parameter names and descriptions, enum values the model picks, fixed result and error text). Owner data passes through unchanged; user-visible app strings (l10n) do not change (FR-008); behaviour does not change (FR-010).

## Phase 1: Setup

- [X] T001 Create sorarin branch `feat/043-english-model-surface` from `fix/reply-in-user-language` in `~/dev/sorarin` (keeps commits 082136b, c0e5d86)
- [X] T002 Confirm sora branch `feat/043-english-model-surface` is cut from `main` and holds the spec commits in `~/dev/sora`

---

## Phase 2: Foundational (blocks every story)

- [X] T003 Add the legacy name table (`new -> old`, server tools, device tools, browser tools, per data-model.md) with `legacy_of(name)` and `current_of(name)` lookups in `server/src/services/tools/legacy.rs`, exported from `server/src/services/tools/mod.rs`
- [X] T004 Test that the legacy table is one-to-one and no old name equals any new name (data-model.md, Validation) in `server/src/services/tools/legacy.rs`
- [X] T005 Add a model-facing Indonesian word scanner test helper (stop list such as `yang`, `untuk`, `dengan`, `jangan`, `kalau`, `pengguna`, `tidak`, `sudah`, `belum`, `hasil`) used by later tests to assert English-only text (SC-002) in `server/src/services/tools/legacy.rs` (test module)

**Checkpoint**: lookups and the English check exist; stories can start.

---

## Phase 3: User Story 1 - Sora answers in the language the owner spoke (Priority: P1) 🎯 MVP

**Goal**: every instruction the model reads is English and the language rule names the message's main language (FR-001, FR-004, FR-005).

**Independent Test**: quickstart.md §2 probe: 20 messages × app `en` and `id` all answered in the message's language; SC-007 mixed messages follow their main language.

- [X] T006 [US1] Rewrite the phone/desktop system prompt in English, same rules and order, tool names per data-model.md, `akhiri_percakapan` fixed to `end_talk`, in `server/src/services/tools/prompt.rs` (`system_prompt_app`)
- [X] T007 [US1] Rewrite `instructions_block`, `memory_block` and `app_context` lines in English in `server/src/services/tools/prompt.rs`
- [X] T008 [P] [US1] Rewrite the chat formatting and rich UI rules in English (component names unchanged) in `server/src/services/tools/rich_ui.rs`
- [X] T009 [P] [US1] Rewrite the Google integration line in English in `server/src/services/tools/google.rs` (`prompt_line`)
- [X] T010 [P] [US1] Rewrite the plugin line in English in `server/src/services/tools/connectors.rs` (`prompt_line`)
- [X] T011 [US1] Rewrite the time/location line and the summary heading in English, and replace `reply_language` text with the main-language rule (research.md R1, mixed messages) in `server/src/http/handlers/chat.rs`
- [X] T012 [P] [US1] Rewrite the web prompt in English in `server/src/services/agent.rs` (`system_prompt_chat`)
- [X] T013 [P] [US1] Rewrite the browser extension prompt in English in `server/src/http/handlers/browser.rs` (`system_prompt_browser`)
- [X] T014 [US1] Rewrite the scheduled automation prompt in English in `server/src/services/agent.rs` (the "scheduled automation" block, ~line 1001) and update the tests that match its text in the same file
- [X] T015 [US1] Update prompt tests to the English text and add an SC-002 scan over every prompt above in `server/src/services/tools/prompt.rs`, `rich_ui.rs`, `server/src/http/handlers/chat.rs`
- [X] T016 [US1] Render the assembled phone prompt to a scratch file with a temporary test, run the paid probe (one sample first, then 20 messages × 2 app languages + SC-007 cases), record results in `specs/043-english-model-surface/quickstart.md` (results section); remove the temporary test

**Checkpoint**: US1 delivers the language fix on its own (old tool names still work).

---

## Phase 4: User Story 3 - Every tool keeps working after the rename (Priority: P1)

**Goal**: English tool names, descriptions, parameters and result texts on server, app and extension (FR-002, FR-003, FR-007), old clients still served.

**Independent Test**: every existing tool test passes under the new names (SC-003); an old-name device tool body and an old extension request are accepted.

### Server tools

- [X] T017 [US3] Rename the core tools and rewrite their specs in English in `server/src/services/agent.rs` (`tools()`, `tool_turn` dispatch, `END_TALK`, `is_google` untouched, `ingat` filter → `remember`) per data-model.md
- [X] T018 [P] [US3] `lists` (was `daftar`): name, params, descriptions, result/error texts in English in `server/src/services/tools/lists.rs`
- [X] T019 [P] [US3] `calendar` (was `kalender`) in `server/src/services/tools/calendar.rs`
- [X] T020 [P] [US3] `notes` (was `catatan`) in `server/src/services/tools/memos.rs`
- [X] T021 [P] [US3] `finance` (was `keuangan`) in `server/src/services/tools/finance.rs`
- [X] T022 [P] [US3] `debts` (was `hutang`) in `server/src/services/tools/debts.rs`
- [X] T023 [P] [US3] `past_sessions` (was `sesi_lama`) in `server/src/services/tools/sessions.rs`
- [X] T024 [P] [US3] `remember` (was `ingat`) in `server/src/services/tools/memory.rs`
- [X] T025 [P] [US3] `calculate` (was `hitung`) in `server/src/services/tools/calc.rs`
- [X] T026 [P] [US3] `web_search` (was `cari_web`) in `server/src/services/tools/web.rs`
- [X] T027 [P] [US3] `find_places` (was `cari_tempat`) in `server/src/services/tools/place.rs`
- [X] T028 [P] [US3] `weather` (was `cuaca`) in `server/src/services/tools/weather.rs`
- [X] T029 [P] [US3] `read_page` (was `baca_halaman`) in `server/src/services/tools/page.rs`
- [X] T030 [P] [US3] `read_attachment` (was `baca_lampiran`) in `server/src/services/tools/attachments.rs`
- [X] T031 [P] [US3] `create_image` (was `buat_gambar`) in `server/src/services/tools/gambar.rs`
- [X] T032 [P] [US3] Google tools: descriptions, params and texts in English, `plan` (was `rencana`) in `server/src/services/tools/google.rs`
- [X] T033 [P] [US3] Connector tool wrapper texts in English (plugin's own tool names and descriptions untouched) in `server/src/services/tools/connectors.rs`
- [X] T034 [P] [US3] Remaining fixed texts in `server/src/services/tools/check.rs`, `text.rs`, `time.rs`, `redact.rs`, `mod.rs` (model-facing only)
- [X] T035 [US3] Point slash commands at the new tool names, matching device tools through `legacy` (user words and hints unchanged) in `server/src/services/tools/slash.rs`
- [X] T036 [US3] `activity()` and `change_activity()` match new names and legacy names in `server/src/http/handlers/chat.rs`
- [X] T037 [US3] Browser tools in English with `contract: 2`; without it serve the old names and parameters (contracts/browser-turn.md) in `server/src/http/handlers/browser.rs`
- [X] T038 [US3] Update server test fixtures to the new names and add: old-name device tool body accepted (contracts/device-tools.md), old extension request served old names, in `server/tests/web_chat_tests.rs` and `server/src/http/handlers/browser.rs` tests

### App device tools

- [X] T039 [P] [US3] `navigate` in `app/lib/features/assistant/phone_tools/tools/navigation_tool.dart`
- [X] T040 [P] [US3] `call` in `app/lib/features/assistant/phone_tools/tools/call_tool.dart`
- [X] T041 [P] [US3] `read_messages`, `reply_message` in `app/lib/features/assistant/phone_tools/tools/message_tools.dart`
- [X] T042 [P] [US3] `play_music`, `music_control` in `app/lib/features/assistant/phone_tools/tools/music_tools.dart`
- [X] T043 [P] [US3] `set_alarm` in `app/lib/features/assistant/phone_tools/tools/alarm_tool.dart`
- [X] T044 [P] [US3] `current_location` in `app/lib/features/assistant/phone_tools/tools/location_tool.dart`
- [X] T045 [P] [US3] `look_camera`, `take_photo`, `look_screen` in `app/lib/features/desktop/desktop_tools.dart`
- [X] T046 [P] [US3] Browser tools in English in `app/lib/features/desktop/browser_tools.dart` and the `browser_` runner in `app/lib/app/services_io.dart`
- [X] T047 [US3] Check whether any live path still emits `kind: tool` (research.md R3); if so match the new names in `app/lib/features/{agenda,notes,library,automations}/data/*_repository.dart`, else leave them and note it in research.md
- [X] T048 [US3] Update affected app tests to the new names in `app/test/features/assistant/` and `app/test/features/desktop/`

### Extension

- [X] T049 [US3] Map the English tool names and parameters and send `contract: 2` in `extension/src/task.js` and `extension/src/api.js`
- [X] T050 [US3] Update extension tests to the new names in `extension/test/`

**Checkpoint**: tools renamed everywhere; old app and old extension still served.

---

## Phase 5: User Story 2 - Titles, memories and plan lines follow the talk's language (Priority: P2)

**Goal**: FR-006, FR-009 (research.md R5).

**Independent Test**: a Japanese talk gets a Japanese title and memory; a plan confirmed, cancelled and failed in a Japanese and a Portuguese talk shows every fixed line in that language (SC-006).

- [X] T051 [US2] Rewrite the title prompt in English, one prompt for every app ("2-5 words in the language the user wrote in") and update the `a_talks_first_answer_also_names_it` matcher in `server/src/services/agent.rs` and `server/tests/web_chat_tests.rs`
- [X] T052 [US2] Rewrite `REMEMBER_PROMPT`, `TIDY_PROMPT`, `COMPACT_PROMPT` in English (facts written in the language the owner used; tidy keeps each fact's language) in `server/src/services/agent.rs`
- [X] T053 [US2] Add plan card field `lang` (data-model.md, Plan card.lang) to the plan rules the model reads in `server/src/services/tools/google.rs` and the plan prompt
- [X] T054 [US2] Replace `tools::english()` with the card's `lang` falling back to the app `lang`; fixed plan lines in one id/en/ja/pt table in `server/src/services/agent.rs`, `server/src/services/tools/check.rs`, `server/src/services/tools/mod.rs`
- [X] T055 [US2] Tests: every plan line exists in id/en/ja/pt; a `ja` card yields Japanese lines; a card without `lang` yields the app language (replaces `plan_texts_follow_an_english_app`) in `server/src/services/agent.rs`
- [X] T055a [US2] Automation notices (`SUB_LINE`, `QUOTA_LINE`, `TIMEOUT_LINE`) in id/en/ja/pt chosen by the owner's app language, with a test per language, in `server/src/actions/automations.rs` (FR-009)

**Checkpoint**: all three stories done.

---

## Phase 6: Polish

- [X] T056 Run the SC-002 scan over every tool spec (`tools_for` output with all Google tools and a sample connector) and fix any Indonesian left in `server/src/services/agent.rs` tests
- [X] T057 `cargo check` once; affected `cargo test` (tools, prompt, chat, browser, agent, `web_chat_tests`) with `TEST_DATABASE_URL`; `flutter analyze` + affected `flutter test`; `node --test` in `extension/`
- [X] T057a Prove SC-005/FR-008: `git diff main -- app/lib/l10n` and `extension/_locales` are empty, and no user-visible string in changed Dart files changed (review the diff), in `app/lib/l10n/` and `extension/_locales/`
- [X] T058 Hot restart the phone app (no server deploy); record which checks wait for the owner's deploy decision (SC-004 end to end) in `specs/043-english-model-surface/quickstart.md`
- [X] T059 Commit per story on both branches (Conventional Commits); no push, no deploy

## Dependencies & Execution Order

- Setup (T001–T002) → Foundational (T003–T005) → US1 (T006–T016) and US3 (T017–T050) can run side by side; US2 (T051–T055a) after T017 (agent.rs renames) → Polish.
- Inside US1: T006–T007 before T015; T011 before T016.
- Inside US3: T017 first (dispatch names); T018–T034 in parallel; T035–T038 after them; app T039–T046 in parallel, then T047–T048; extension T049 → T050.

## Parallel Example: User Story 3

```text
T018 lists.rs   T019 calendar.rs   T020 memos.rs   T021 finance.rs   T022 debts.rs
T039 navigation_tool.dart   T040 call_tool.dart   T041 message_tools.dart   T043 alarm_tool.dart
```

## Implementation Strategy

1. MVP = US1: English prompts + main-language rule; probe proves SC-001/SC-007 even with old tool names.
2. US3: rename tools on all sides behind the legacy table.
3. US2: titles, memories, four-language plan lines.
4. Each story ends with its affected tests and a commit; nothing is pushed or deployed.
