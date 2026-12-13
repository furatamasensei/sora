# Research: English-only model surface

## R1. Why replies came out in English

- **Decision**: English-only instructions plus one explicit language rule placed last.
- **Rationale**: Log of 2026-12-13 23:23: STT `ja` "そら日本語は難しいです" → English reply; the model itself said "the app is set to English". The prompt was Indonesian, the override English ("always reply in English"), the owner Japanese. A probe on `anthropic/claude-haiku-5.5` with the English rule answered 5/5 messages (ja kana, ja romaji, id, en, pt) in the message's language ($0.0005).
- **Alternatives**: keep Indonesian prompt + stronger rule (owner rejected: the mix is the problem); per-language prompts (four copies to keep in step, against constitution II).

- **Mixed messages (owner, 2026-12-14)**: the rule names the message's main language, not its last words: "the language most of the message is written in; terms, words and short phrases from another language inside it, including a closing line, do not decide it; when none dominates, keep the talk's language so far, then the app's." The current rule text on `fix/reply-in-user-language` ("the language the owner's latest message is in") is rewritten to this and the probe gains the SC-007 cases.

## R2. Old clients after the rename

- **Decision**: one legacy table on the server, `new_name -> old_name`, used in three places only:
  1. Device tools: the app sends its own specs; an old app's Indonesian names are offered as they come (no server change needed). Server code that names a device tool (slash commands, activity words, prompt references) matches both names through the table.
  2. `/browser/turn`: the extension sends `"contract": 2`; without it the server offers and expects the old Indonesian browser tool names and parameters (the old extension maps calls by name).
  3. Nothing else: `/chat` events carry activity keys and change kinds, not tool names (chat.rs `activity()`), so old apps read them unchanged.
- **Rationale**: one table, three lookups, deleted once old builds are gone.
- **Alternatives**: version the whole tool list per client (two lists to maintain); break old clients (spec FR-007 forbids).

## R3. App code that matches tool names

- **Finding**: `agenda_repository.dart`, `notes_repository.dart`, `library_repository.dart`, `automations_repository.dart` check `e.kind == 'tool'` with Indonesian names (`kalender`, `catatan`, `buat_gambar`, `otomasi`). The server `/chat` stream never sends `kind: tool` (it sends `activity`, `changed`).
- **Decision**: confirm in implementation whether any live path still emits `kind: tool` (Gemini Live voice, desktop engine); if one does, match the new English names there; if none does, leave the dead checks out of this feature (no behaviour change) and note them.
- **Result (implementation)**: no live path emits `kind: tool` or `tool_result`: the server stream sends `start`, `activity`, `part`, `done`, `title`, `memory`, `device_call`, `end`, `failed`, and the app's transport passes those kinds through; nothing in the app or extension sends `tool`. The four checks are dead and stay unchanged (refresh still comes from `changed`).

## R4. Stored data

- **Finding**: sessions store user/assistant text only; automations store the owner's instruction text; memories, notes, to-dos are owner data. No stored record holds a tool name.
- **Decision**: no migration for tool names. One column is added for FR-009: `automations.lang` (the app language the automation was saved in, empty before 043, which keeps the Indonesian lines), because a scheduled run has no talk or request to take a language from.

## R5. Fixed owner-facing lines in four languages (FR-009)

- **Finding**: `tools::check` and `agent.rs` hold en/id pairs keyed on `tools::english()` (app language ≠ id).
- **Decision**: the plan card the model already writes as JSON gains one field, `"lang": "id"|"en"|"ja"|"pt"`, the language of the talk (the model has just judged it for its reply). Every fixed line about a plan (confirm prompt, done, step failed, cancelled) is read from one table with `id`, `en`, `ja`, `pt` keyed on the card's `lang`; a card without a valid `lang` falls back to the app's language (`lang` sent by the app). Replaces the `tools::english()` bool.
- **Alternatives**: detect the language from the owner's text on the server (word lists for id/pt/en are unreliable); ask for a language tag on every turn (extra tokens on every reply); always the app language (fails SC-006).

## R6. Measuring SC-001

- **Decision**: probe script (scratch, not shipped) sends 20 owner messages through the real assembled prompt (rendered by a unit test into a file) with app `en` and `id`; cost read from `usage.cost`, one sample first (paid-API rule).

## R7. Tool naming

- **Decision**: lower snake case English, verb-first for actions and nouns for multi-action tools, matching the existing Google tools (`sheets_create`). Full table in data-model.md. Parameter names become English too (`jam` → `time`, `kontak` → `contact`, `isi` → `text`, `nomor` → `number`, `teks` → `text`, `kirim` → `submit`, `arah` → `direction`).
