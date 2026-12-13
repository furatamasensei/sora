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
