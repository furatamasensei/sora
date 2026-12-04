# Implementation Plan: BYOK

**Branch**: `025-byok` | **Date**: 2026-12-04 | **Spec**: `specs/025-byok/spec.md`

## Summary

Store each account's provider keys sealed in Postgres, keep one route per capability, and teach the existing proxy to
resolve the capability first: a BYOK route sends the call to the owner's provider with their key and skips quota,
metering and the plan's model rewrite; otherwise the current path runs untouched. Anthropic and Gemini get adapters
(request, reply and SSE translation) so the app keeps speaking OpenAI chat/completions. A Settings page manages keys and
routes. Server work lives in `sorarin-byok`, app work in `sora-byok`.

## Technical Context

**Language/Version**: Rust 2024 (server, `laravel-rust`), Dart/Flutter (app)
**Primary Dependencies**: laravel-rust (db, http client, stream), serde_json; Flutter + flutter_bloc + Dio
**Storage**: PostgreSQL (new `api_keys`, `api_key_routes`, `byok_usage`), sealed with `SETTINGS_KEY`
**Testing**: cargo integration tests with axum mock providers; Flutter widget/unit tests
**Target Platform**: Linux server, Android/desktop/web app
**Project Type**: web service + mobile/desktop app

## Constitution Check

- **I Evidence**: every claim in the report comes from the files and tests listed here; no build is run by this agent
  (the root runs them).
- **II Smallest complete change**: new tables/rows only where the existing blobs cannot hold a per-provider secret
  without touching every kind; the proxy keeps one flow with a BYOK branch; no new dependency.
- **III Privacy**: keys sealed, never returned, never logged; the app only ever sees provider + last four.
- **IV One codebase**: the wire format does not change; every device and automations get BYOK through the proxy.
- **V Plain language**: the app page's strings are localized in en/id/ja/pt.

Bends: none.

## Project Structure

```text
specs/025-byok/
├── spec.md
├── plan.md
├── data-model.md
├── quickstart.md
└── tasks.md

sorarin-byok/server/
├── database/migrations/2026_12_05_000001_byok.rs
├── src/actions/byok.rs            # registry, sealing, routes, adapters, BYOK forward
├── src/actions/proxy.rs           # capability branch before quota
├── src/http/handlers/keys.rs      # /keys endpoints
├── src/routes/mod.rs              # routes outside the subscription gate
├── src/http/middleware/app_tier.rs# chat route unlocks paid features
├── src/actions/records.rs         # byok usage counter
├── src/services/caches.rs         # model list cache
└── tests/byok_tests.rs

sora-byok/app/
├── lib/features/byok/data/byok_models.dart
├── lib/features/byok/data/byok_repository.dart
├── lib/features/byok/bloc/byok_cubit.dart
├── lib/features/byok/view/byok_page.dart
├── lib/features/byok/view/widgets/{key_row,add_key_sheet,route_row,provider_picker}.dart
├── lib/app/router.dart            # /keys
├── lib/features/settings/view/settings_page.dart
├── lib/app/app_cubit.dart         # prefetch
├── lib/l10n/app_{en,id,ja,pt}.arb
└── test/features/byok/{byok_page_test.dart,byok_repository_test.dart}
```

## Phases

0. **Research**: provider endpoints (base URL, chat path, models path, auth header, capability set), written in
   `data-model.md`; the proxy's capability rule from `proxy.rs`.
1. **Data + actions**: migration, sealing CRUD, routes, model cache, BYOK usage.
2. **Adapters**: OpenAI-compatible passthrough (with multipart model swap), Anthropic Messages, Gemini generateContent;
   request/reply/stream translation; tool calls and results.
3. **Proxy + gates**: capability branch, no-charge recording, paid-feature unlock, quota Pro report.
4. **App**: repository, cubit, page, settings row, router, four locales, tests.
5. **Verification**: `flutter analyze` on touched files, `flutter gen-l10n`; tests listed for the root.
