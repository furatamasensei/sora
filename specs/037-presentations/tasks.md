# Tasks: Presentations

**Input**: `/specs/037-presentations/` (spec), design `docs/superpowers/specs/2026-12-06-slides-design.md`,
plan `docs/superpowers/plans/2026-12-06-presentations.md`

## Server (`sorarin`)

- [ ] T001 `deck.rs`: parse + limits + fraction→EMU + the three batch bodies, with unit tests
- [ ] T002 `Google`: create presentation, batch, slide text, page thumbnails, fetch bytes, delete file
- [ ] T003 `slides_api` through constant, config env, `Sorarin`, accessor, overrides, test harness
- [ ] T004 `presentations` table: model, migration, `records::blob`/`set_blob` arms, account deletion
- [ ] T005 `records::decks` and `records::deck_add` (newest first, keep 50), with tests
- [ ] T006 `integrations::slides_create` (plan write tool) incl. temporary Drive pictures and cleanup on failure
- [ ] T007 `integrations::slides_read`
- [ ] T008 `GET /library?kind=presentation`, unknown kind refused
- [ ] T009 Tool specs, `ALL`/`label`/`FILE_TOOLS`/`is_google`/activity for `slides`
- [ ] T010 Integration tests: a whole deck, and a deck that fails halfway leaving nothing

## App (`sora`)

- [ ] T011 `LibraryRepository.decks()` + `LibraryDeck`, with tests
- [ ] T012 `DeckViewer` (PageView, counter, Share, Open in Google Slides)
- [ ] T013 Library two tabs, Presentasi first, each keeping its own scroll and state, with a widget test
- [ ] T014 OpenUI `Deck` card + chat test; `rich_ui` prompt rule and component list
- [ ] T015 Integrasi tile: scope map, logo, labels, texts, plugin story, plan card/chat sets, `slides.png`
- [ ] T016 Labels in the four languages + `gen-l10n`

## Gate (parent)

- [ ] T017 `cargo check` + `cargo test --lib services::deck` + `cargo test --test library_tests --test presentation_tests --test integrations_tests`
- [ ] T018 `flutter analyze` + affected app tests (`library_repository_test`, `library_page_test`, `openui_view_test`)
- [ ] T019 On the phone: ask for a deck, confirm, see the card, open it, find it in Library, open in Google Slides