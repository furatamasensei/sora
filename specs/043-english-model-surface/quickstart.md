# Quickstart: validating 043 locally (no live deploy)

## Prerequisites

- Local test DB container `sorarin-testdb` running (`docker ps`), `TEST_DATABASE_URL=postgres://postgres:testpw@127.0.0.1:55433/sorarin_test?sslmode=disable`
- Phone on wireless adb, one `flutter run -d <phone>` attached

## 1. Server tests (affected only)

- `cargo test -p sorarin-server --lib` filtered to the changed modules (tools, prompt, chat, browser, agent)
- `cargo test -p sorarin-server --test web_chat_tests`
- Expected: all pass; new tests prove (a) no Indonesian word list hits in any model-facing string, (b) legacy table is one-to-one, (c) an old-name device tool body is accepted, (d) `/browser/turn` without `contract` offers the old names, (e) plan lines exist in id/en/ja/pt and follow the card's `lang`.

## 2. Language probe (SC-001, paid)

- Render the assembled phone prompt with a unit test into a scratch file.
- Run one sample with the exact request and read `usage.cost`; then run 20 messages (5 × ja incl. romaji, id, en, pt) with app `en` and again with `id`.
- Expected: 40/40 replies in the message's language, no translation glosses.

## 3. App

- `flutter analyze` on touched files; `flutter test` on the changed phone/desktop tool tests.
- Hot restart on the phone; a device-tool turn needs the server, so the end-to-end check of SC-004 waits for the owner's deploy decision.

## 4. Extension

- `node --test` in `extension/`; the task map handles the English names and sends `contract: 2`.

## 5. Result (2026-12-14, implementation)

- `cargo check --tests` clean; affected lib tests 174/174; integration `agent_tools`, `automations`, `voice`, `integrations`, `db`, `image`, `connectors`, `library`, `calendar_agenda`, `account_isolation`, `laravel_migration`, `byok` pass. `web_chat_tests::a_compaction_refuses_a_malformed_talk` fails as it already did before 043 (it expects a 4001-character turn refused, `MAX_TURN` is 200000).
- `flutter analyze` on touched files clean; affected flutter tests pass; `node --test` 100 pass.
- `git diff main -- app/lib/l10n extension/_locales` is empty.
- Phone app hot restarted. Waiting for the owner's deploy decision (no server deploy): SC-004 end to end (old and new app against the deployed server), the `automations.lang` migration on the live database, and the paid language probe T016.

## 6. Language probe T016 (2026-12-14)

- Rendered with a temporary test (removed): the phone prompt, rich UI rules, time line, `reply_language`, every core tool;
  model `anthropic/claude-haiku-5.5` (server default), live price $0.10/M in, $0.50/M out. One sample: 13442 tokens in,
  74 out, `usage.cost` $0.00138. Full run of 50 samples $0.0734; with retries about $0.087 in all.
- SC-001 (20 messages × app en and app id): every reply with text is in the message's language (ja incl. romaji, id,
  en, pt). Not observable: the romaji "kyou wa nani o shitara ii" called `read_agenda`/`read_todos` in both runs (no
  text), and two app-id Indonesian replies hit the probe's own `max_tokens: 300` cap (finish `length`); a rerun of one
  answered in Indonesian.
- SC-007: 5/5 mostly-Indonesian mixed messages answered in Indonesian; 4/5 mostly-English messages answered in English,
  the fifth ("jajan is my weakness") called `read_finance` with no text.
- Script and raw output: scratchpad `t016_probe.py`, `t016_cases.json`, `t016_out.jsonl` (not kept in the repo).
