# Implementation Plan: Google file picker and Google Forms

**Branch**: `028-google-picker-forms` | **Date**: 2026-12-04 | **Spec**: [spec.md](spec.md)

## Summary
A server-hosted Google Picker page records the files a user chooses as files Sora knows (`origin: "picked"`), so
the existing Docs/Sheets/Drive tools read and change them under `drive.file`. Google Forms becomes a sixth
integration: the server creates, edits and reads forms (and their responses) under `drive.file`; core exposes
`forms_read` and the plan-only writes `forms_create` / `forms_update`; the app lists Forms with its logo and opens
the picker from the Drive, Docs and Sheets pages.

## Technical Context
**Language/Version**: Rust 2021 (server `sorarin/server`, `core`), Dart/Flutter (app)
**Primary Dependencies**: laravel-rust (server), Google Forms API v1, Google Picker (JS, served page), url_launcher (app, already present)
**Storage**: the account's integration grant (existing `files` map of `FileRecord`s)
**Testing**: `cargo test -p sorarin-server` (unit + `tests/` integration with a fake Google), `cargo test -p sora-core --lib integrations::`, `flutter test test/features/integrations`
**Target Platform**: Azure Container App server; Android phone and desktop app
**Constraints**: no restricted scopes (spec FR-011); every write behind the existing `rencana` plan (FR-005); Picker API key served only by the server page, restricted to the server's origin and the Picker API (constitution III)
**Scale/Scope**: per-account, a few dozen files and forms

## Constitution Check
- I Evidence: `drive.file` acceptance for forms.create, batchUpdate and responses.list checked in Google's reference (research.md). PASS
- II Smallest change: picked files reuse `FileRecord` and the existing tools; Forms mirrors the Docs integration's shape. PASS
- III Privacy: no provider key in the app; the Picker key is a browser key the server page carries, origin-restricted. PASS
- IV One codebase: tools live in `core/src/integrations.rs`, shared by phone and desktop. PASS
- V Plain Indonesian: the picker is Google's own chooser behind one button; no technical step. PASS

## Project Structure
```
sorarin/server/src/actions/integrations.rs   # forms tool id + scope, picked-file record, forms actions
sorarin/server/src/services/google.rs        # Forms API calls (create, batchUpdate, get, responses), access token for the picker
sorarin/server/src/http/handlers/integrations.rs  # picker session/page/picked, forms handlers
sorarin/server/src/routes/mod.rs              # routes
sorarin/server/src/config/services.rs         # GOOGLE_FORMS_API, GOOGLE_PICKER_API_KEY, GOOGLE_PROJECT_NUMBER
sorarin/server/resources/picker.html          # the picker page
sora/core/src/integrations.rs                 # FORMS, forms_read, forms_create, forms_update, prompt line
sora/app/lib/features/integrations/…          # Forms logo + name, "Pilih dari Drive" button
sora/app/assets/integrations/forms.png
```
