# Tasks: Langganan Bulanan + Kuota Pemakaian AI

**Input**: `specs/008-subscription-quota/` (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)
**Tests**: included (TDD is mandatory in this project: write each test first and see it fail).

## Phase 1: Setup

- [X] T001 Add `subscriptions` (data-model.md `subscriptions.token`, `.sub`, `.product_id`, `.state`, `.expiry`, `.updated_at`) and `usage` (data-model.md `usage.sub`, `.period_end`, `.usd`) tables with `CREATE TABLE IF NOT EXISTS` + index on `subscriptions(sub)` in server/migrations/001_init.sql
- [X] T002 Add `futures-util` to server/Cargo.toml (rustls-only build stays clean); run `cargo hakari generate` and check `cargo tree -i openssl-sys --target aarch64-linux-android` in app/native/hub matches nothing
- [X] T003 [P] Add `in_app_purchase` to app/pubspec.yaml

## Phase 2: Foundational

- [X] T004 Add state fields to `AppState` in server/src/main.rs: `play_api`, `play_token_url` (mockable bases), `play_package`, `play_sa` (parsed service-account JSON from `PLAY_SERVICE_ACCOUNT` base64), `play_token` cache, `subs_cache` (data-model.md Server state), `rtdn_audience`, `rtdn_push_sa`, `quota_usd` (default 4.82), `free_subs`; wire env reading in `main()` and the test state builder
- [X] T005 Write failing tests then add db queries in server/src/db.rs: `sub_upsert`, `sub_owner(token)`, `sub_status(sub) -> (active, period_end)` (active rule per data-model.md `subscriptions.state` + `.expiry`), `usage_get(sub, period_end)`, `usage_add(sub, period_end, usd)` atomic per data-model.md `usage.usd`
- [X] T006 Write failing tests then create server/src/play.rs core: service-account JWT (RS256 via `jsonwebtoken`) → access token from `play_token_url`, cached until 60 s before expiry; `fetch(token)` calling `{play_api}/applications/{pkg}/purchases/subscriptionsv2/tokens/{token}` and mapping `subscriptionState`, `lineItems[0].expiryTime`, `lineItems[0].productId`, `externalAccountIdentifiers.obfuscatedExternalAccountId`, `acknowledgementState` (research.md R3); `acknowledge(product, token)`
- [X] T007 [P] Write failing tests then add `pub fn blocked(err: &str) -> Option<String>` in core/src/net.rs per contracts/refusals.md (decide by `kode`, Indonesian month names for `reset`; OpenRouter's own 402 without `kode` → None)
- [X] T008 [P] Keep the first 300 chars of the body in non-2xx errors at core/src/agent.rs:386 (like `json_reply`) so `kode`/`reset` reach `blocked`

**Checkpoint**: storage, Play client and refusal mapping ready.

## Phase 3: User Story 1 - Berlangganan untuk membuka app (P1) 🎯 MVP

**Goal**: unsubscribed accounts are locked everywhere; a verified Play purchase opens the app on all devices.
**Independent test**: quickstart.md "Server" gate + subscription bullets; app subscribe phase test.

- [X] T009 [US1] Failing tests in server/src/play.rs (mock Play API + token endpoint): `POST /subscription` ACTIVE + matching `obfuscatedExternalAccountId` → 200 and `/notes` opens; mismatch → 403; token stored for another `sub` → 403; Google 500 → 502; pending ack → acknowledge called
- [X] T010 [US1] Implement `POST /subscription` and `GET /quota` handlers in server/src/play.rs per contracts/server-api.md (`obfuscatedAccountId` = sha256 hex of `sub`, research.md R4); clear `subs_cache` for that `sub`
- [X] T011 [US1] Failing tests then add `require_subscription` middleware in server/src/main.rs: after `require_caller`, on all signed-in routes except `/subscription` and `/quota`; `FREE_SUBS` bypass; 60 s `subs_cache`; refetch once from Google when stored expiry passed but state was active (research.md R5); refusal `402 {"error":"langganan tidak aktif","kode":"langganan"}`; when the Google refetch fails keep the stored state (spec Edge Cases); glasses device tokens use the owner `sub`
- [X] T012 [P] [US1] Create app/lib/features/subscription/data/subscription_repository.dart: `quota()` (`GET /quota`), `verify(token, product)` (`POST /subscription`), purchase via `in_app_purchase` with `applicationUserName` = sha256 hex of the account `sub`, restore, `completePurchase` after the server says active
- [X] T013 [P] [US1] Failing widget/cubit tests in app/test/features/subscription/ for: `/quota aktif:false` → subscribe phase; purchase success → home; desktop shows "Berlangganan lewat app Sorarin di Android" + "Cek lagi" without buy buttons
- [X] T014 [US1] Add `AppPhase.subscribe` in app/lib/app/app_cubit.dart (checked after sign-in via `quota()`), route `/subscribe` in app/lib/app/router.dart, and a dio interceptor turning 402 `kode: langganan` into that phase (app/lib/app/services.dart)
- [X] T015 [US1] Create app/lib/features/subscription/view/subscribe_page.dart and its cubit (product price from Play, "Langganan", "Pulihkan pembelian", plain Indonesian errors; desktop variant), reusing the To-do screen's widgets and spacing
- [X] T016 [P] [US1] Phone hub: on `agent.ask` Err, use `net::blocked` line as Sora's chat reply instead of the generic failure in app/native/hub/src/actors/phone/mod.rs and app/native/hub/src/actors/phone/chat.rs
- [X] T017 [P] [US1] Desktop: same in host/src/assistant.rs and host/src/hub.rs (chat_ev "failed" text)
- [X] T018 [P] [US1] Glasses: same in firmware/src/engine.rs (log the line, play the error tone)

**Checkpoint**: US1 works with a mocked Google; owner-only Play setup documented in T029.

## Phase 4: User Story 2 - Pemakaian AI dibatasi per periode (P1)

**Goal**: real cost of every AI call is recorded; AI refused at `QUOTA_USD` until the period renews.
**Independent test**: quickstart.md metering + quota bullets.

- [X] T019 [US2] Failing tests in server/src/meter.rs: OpenRouter JSON `usage.cost`; SSE stream split across chunks with the usage chunk last → cost found and bytes unchanged; Groq `duration` 3.2 → billed 10 s, 65 → 65 s at $0.111/h; missing duration → request bytes/32000; Tavily basic $0.008, advanced $0.016; non-2xx without cost → 0
- [X] T020 [US2] Implement server/src/meter.rs (prices as constants with source + date 2026-12-01) and the stream tap (`futures_util::StreamExt::map`)
- [X] T021 [US2] Failing tests then wire metering into `forward` in server/src/main.rs: force `usage.include=true` in OpenRouter JSON bodies; pre-check `usage_get` ≥ `quota_usd` → `402 {"error":"kuota habis","kode":"kuota","reset":"YYYY-MM-DD"}` (WIB date of period end); after reply `usage_add` (data-model.md `usage.period_end` = current subscription expiry); `FREE_SUBS` not metered; non-AI routes unaffected
- [X] T022a [US2] Failing test then TTS exemption in `forward` (server/src/main.rs): a TTS request whose only user text equals a contracts/refusals.md line passes the gate and quota, unmetered; any other text is still refused
- [X] T022 [US2] Close `opencode` and `groq chat/completions` in server/src/proxy.rs and update its test
- [X] T023 [P] [US2] Switch `transcribe_file` to `verbose_json` in core/src/speech.rs (reads `text` only) and adjust its test

**Checkpoint**: quota enforced; renewal (new expiry) resets to 0.

## Phase 5: User Story 3 - Melihat sisa kuota (P2)

**Goal**: Settings shows "Pemakaian" with a bar and percent only.
**Independent test**: `persen: 37` → bar ≈ 0.37 and "37%"; `/quota` body has only `aktif`, `persen`, `reset`.

- [X] T024 [US3] Failing server test: `/quota` keys are exactly `aktif`, `persen`, `reset`; `persen` capped at 100 (data-model.md `usage.usd` rule) in server/src/play.rs
- [X] T025 [P] [US3] Failing widget test in app/test/features/settings/usage_row_test.dart, then add the "Pemakaian" row (`LinearProgressIndicator` + "NN%") to app/lib/features/settings/view/settings_page.dart using `SubscriptionRepository.quota()`
- [X] T026 [P] [US3] App snackbar for 402 `kode: kuota` with the `blocked` wording (date) in the dio interceptor (app/lib/app/services.dart)

## Phase 6: User Story 4 - Status mengikuti Google langsung (P2)

**Goal**: RTDN updates accounts immediately.
**Independent test**: quickstart.md RTDN bullets.

- [ ] T027 [US4] Failing tests in server/src/play.rs (mock JWKS): bad/foreign JWT → 401 and no change; valid `voidedPurchaseNotification` → state `revoked`, next call 402; `subscriptionNotification` renewal → new expiry, usage 0%; unknown token → 200, nothing stored
- [ ] T028 [US4] Implement public `POST /play/rtdn` in server/src/play.rs + route in server/src/main.rs (verify OIDC `aud` = `rtdn_audience`, `email` = `rtdn_push_sa`, `email_verified`; refetch via `fetch`; clear `subs_cache`)

## Phase 7: Polish

- [ ] T029 [P] Write docs/play-billing-setup.md: release upload key (replace debug signing in app/android/app/build.gradle.kts), Play Console app + merchant profile, product `sora_bulanan` (~$10, IDR), license testers + internal track, service account with Play API access, Pub/Sub topic + push subscription to `/play/rtdn` (audience, push SA), server env vars, `FREE_SUBS` for the team before deploy
- [ ] T030 Run scoped checks: `cargo test -p sorarin-server` (subscription/quota/meter/rtdn), `cargo test -p sora-core --lib net speech`, `flutter test test/features/subscription test/features/settings`, `flutter analyze` + `cargo clippy` on touched crates; one real OpenRouter call through a local server: recorded `usage.usd` within 1% of `usage.cost` (SC-002)
- [ ] T031 Hot reload on the phone (`flutter run` attached, cargokit patch checked) and walk quickstart.md App section with a mocked `/quota`

## Dependencies

- Setup (T001–T003) → Foundational (T004–T008) → US1 (T009–T018) → US2 (T019–T023) → US3 (T024–T026); US4 (T027–T028) needs only Foundational + T010.
- US2 needs US1's gate (period end comes from the subscription).

## Parallel examples

- Foundational: T007 and T008 (core) alongside T005/T006 (server).
- US1: T012, T013 (app) and T016–T018 (devices) while T009–T011 (server) proceed.
- US3: T025 and T026 together.

## Implementation strategy

MVP = US1 (paid gate) + US2 (quota): together they stop losses. Then US3 (visibility), US4 (refund-proof), Polish.
