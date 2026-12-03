# Feature Specification: External Payments (Xendit + Dodo)

**Feature Branch**: `020-external-payments`

**Created**: 2026-12-03

**Status**: Draft

**Input**: Desktop and web need a way to subscribe without Google Play: Xendit (Indonesia, IDR, card or
e-wallet) and Dodo Payments (global, USD, card) auto-renewing subscriptions, plus Xendit QRIS one-time
credit top-ups. Android keeps Google Play only.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Subscribe on a computer (Priority: P1)

A signed-in account with no subscription opens the app on a laptop. The subscribe page offers two
providers (Xendit in IDR for Indonesian customers, Dodo in USD elsewhere), pre-selects one from the
device language, opens the provider's hosted checkout in the browser, and moves into the app by itself
once the provider's webhook has activated the subscription.

**Why this priority**: without it a computer cannot be used at all.

**Independent Test**: with the provider API mocked, create a checkout, send its signed webhook, and
watch `/quota` turn active and the app leave the subscribe page.

**Acceptance Scenarios**:

1. **Given** no active subscription, **When** the page opens on an Indonesian-language computer,
   **Then** Xendit/IDR is preselected; on any other language Dodo/USD is.
2. **Given** a chosen provider, **When** the buyer taps subscribe, **Then** the browser opens the
   provider's hosted checkout and the app polls until activation, then continues with no extra tap.
3. **Given** a provider without keys on the server, **Then** it is shown as unavailable and never
   crashes the page.
4. **Given** the account already has an active subscription (including Google Play), **Then** no new
   checkout can be created (no double charge).

---

### User Story 2 - Renewal, cancellation and past due (Priority: P2)

Xendit and Dodo webhooks keep the stored subscription in step: activation starts the period, renewal
moves its end, cancellation keeps access until the paid period ends, and a failed/past-due payment
locks the account. The profile offers "Kelola langganan" for these providers.

**Why this priority**: an auto-renewing subscription without webhook bookkeeping charges people who
lost access or gives service away.

**Independent Test**: replay signed events (activate, renew, cancel, fail) with fixed timestamps and
assert `/quota` and locked routes.

**Acceptance Scenarios**:

1. **Given** a valid activation event, **Then** the account is active until the event's period end.
2. **Given** a renewal event, **Then** the period end moves and the quota percentage restarts.
3. **Given** a cancellation event, **Then** the account stays active until the period end.
4. **Given** a failed renewal, **Then** the account is locked (past due) without losing stored data.
5. **Given** a duplicated event id, **Then** nothing is applied twice.

---

### User Story 3 - Buy extra quota with QRIS (Priority: P3)

An active desktop/web customer buys extra quota: picks an IDR pack, sees a QRIS QR code, pays with any
Indonesian bank or e-wallet app, and the QR page confirms by itself; the extra USD budget applies to
the current period.

**Why this priority**: a heavy user hits the quota before renewal; credits keep them going.

**Independent Test**: with the Xendit QR API mocked, create an order, mark it paid, and assert the
period's used amount drops by the pack's USD value and a duplicate webhook adds nothing.

**Acceptance Scenarios**:

1. **Given** an active account and Xendit configured, **When** a pack is bought, **Then** a QR string
   and its expiry are shown and polled.
2. **Given** the QR was paid, **Then** the page says so and the quota bar reflects the added budget.
3. **Given** an expired QR, **Then** the page says it expired and offers another pack.
4. **Given** Android, **Then** credits are not offered (Play policy).

---

### Edge Cases

- Provider keys missing: provider marked unavailable; credits hidden; no crash.
- Provider HTTP down or 5xx: the page says it could not open, the account stays as it was.
- Webhook signature wrong, stale (Dodo), or token wrong (Xendit): 401, nothing applied.
- Unknown/replayed event: 200, nothing applied.
- Webhook for an unknown account reference: 200, nothing stored.
- Payment succeeded but the user closed the browser: the webhook still activates; a later launch sees it.
- A Play subscriber on a computer: active everywhere, no second charge.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The server MUST support subscription sources `play`, `xendit` and `dodo` on the
  existing subscription record, with `play` as the default for existing rows.
- **FR-002**: The subscribe page on desktop/web MUST offer Xendit (IDR) and Dodo (USD), default by
  device language (`id` → Xendit, otherwise Dodo), skipping unavailable providers.
- **FR-003**: Starting a subscription MUST create a provider hosted checkout and return its URL; the
  app MUST open it in the browser and poll the account until active.
- **FR-004**: Subscription creation MUST be refused for an account already active from any source.
- **FR-005**: The server MUST expose provider availability and prices to the client.
- **FR-006**: Xendit webhooks MUST be authenticated with the `x-callback-token` header (constant-time
  compare) and Dodo webhooks with Standard Webhooks HMAC-SHA256 over
  `webhook-id.timestamp.body`, rejecting timestamps older than five minutes.
- **FR-007**: Webhooks MUST be idempotent by provider event id.
- **FR-008**: Activation, renewal, cancellation and past-due events MUST map to the existing
  active/expired quota rules; cancellation keeps access until the period end.
- **FR-009**: Credit packs MUST be configured on the server (IDR price → USD added) with defaults;
  QRIS orders MUST be created for active accounts only, shown as a QR code, and polled.
- **FR-010**: A paid credit order MUST add its USD to the current period exactly once.
- **FR-011**: The profile MUST show "Kelola langganan" for Xendit/Dodo subscriptions, allowing
  cancellation at period end; Google Play's own management link stays unchanged.
- **FR-012**: Android MUST keep Google Play only and MUST NOT offer credits.
- **FR-013**: All user-facing strings MUST exist in the four app languages (en, id, ja, pt).
- **FR-014**: Missing provider configuration MUST never crash a request.

### Key Entities

- **Subscription source**: which provider owns a subscription record (play, xendit, dodo).
- **Payment link**: an opaque reference created for one checkout, tying a webhook back to an account
  without sending the account id to the provider.
- **Credit order**: one QRIS top-up (IDR amount, USD credit, QR payload, expiry, status).
- **Processed payment event**: provider event id, kept to make webhooks idempotent.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new desktop buyer reaches the app in under two minutes on a normal connection.
- **SC-002**: 100% of accepted webhooks leave the account state equal to a replay-safe computation
  (duplicate events change nothing).
- **SC-003**: A wrong signature/token never changes an account (401 for every attempt).
- **SC-004**: No user can be charged twice for the same period (active accounts refused at checkout).
- **SC-005**: Every new screen and message appears in all four languages.

## Assumptions

- Provider sandbox credentials are supplied by the owner; the repository ships placeholders only.
- Prices match the Google Play plan (`sora_bulanan`, shown in tests as Rp165.000); the IDR/USD
  values are server config and may be changed without an app release.
- The web client will reuse the same HTTP API; only the Flutter desktop UI is built here.
- Payment provider receipts/tax are handled by the provider; the server stores no card data and
  sends no email or account id to providers.
- Xendit's subscription-session and plan field names follow the published docs at implementation
  time; any mismatch is fixed in the service layer (see plan's Risks).
