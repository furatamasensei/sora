# Feature Specification: Subscription Tiers

**Feature Branch**: `024-subscription-tiers`

**Created**: 2026-12-04

**Status**: Draft

**Input**: Sora sells one plan today. It needs four tiers — Free, Pro (today's plan and price), Max (USD 100 a
month) and Ultra (USD 200 a month) — with a quota proportional to the price, the same models (Max and Ultra may
pick a stronger one), a real Free plan that works on every platform without a subscription, and server-enforced
limits for it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in and use Sora for free (Priority: P1)

Someone installs the app on a phone, a laptop or the web, signs in with Google, and lands in Sora without paying.
Chat runs on an OpenRouter free model; after 30 messages in a day the app says the daily limit is used up and
offers the plans. Speech-to-text works up to 10 minutes a day.

**Why this priority**: a new account could not use a computer at all before this (the hard subscribe gate), and a
free user is the funnel into every paid plan.

**Independent Test**: with no subscription row, `GET /quota` reports `aktif: true, tingkat: "free"`, a chat is
answered with the configured free model, and the 31st chat of the day is refused with `daily_limit` carrying the
next day.

**Acceptance Scenarios**:

1. **Given** an account with no subscription, **When** it opens on any platform, **Then** the app opens normally
   and `/quota` says Free with today's remaining messages.
2. **Given** a Free account, **When** it sends 30 chat messages in a WIB day, **Then** the 31st is refused with
   `402 daily_limit`, `jenis: "pesan"` and the next date, and the app shows the limit plus a link to the plans.
3. **Given** a Free account, **When** it uploads speech adding up to more than 10 minutes today, **Then** the
   upload is refused with `daily_limit`, `jenis: "suara"`.
4. **Given** a Free account, **When** it asks for a paid model, **Then** the call still runs on the Free model.
5. **Given** a Free account, **When** it opens Automations or a Google integration, **Then** the server refuses with
   `402 tier_required` and the app shows a Pro badge that opens the plans page.

### User Story 2 - Buy Max or Ultra (Priority: P1)

A signed-in account opens the plans page, sees the four plans side by side with its current one marked, picks Max
and buys it: Google Play on Android, Xendit (IDR) or Dodo (USD) on a computer. The new plan applies once the
provider confirms; its quota is ten times Pro's.

**Independent Test**: with the provider mocked, buy Max, let the signed webhook arrive, and assert `/quota` reports
`tingkat: "max"` and the budget the price gives.

**Acceptance Scenarios**:

1. **Given** a Free or past-due account, **When** it opens the plans page, **Then** all four plans are listed with
   the price for the provider on screen and the current one marked.
2. **Given** a Free account on Android, **When** Max is chosen and bought, **Then** Play opens `sora_max` and the
   server verifies that purchase.
3. **Given** a Free account on a computer, **When** Max is chosen with Xendit, **Then** the hosted checkout charges
   the Max IDR price and its webhook stores the Max tier.
4. **Given** a Pro account, **When** it checks out Ultra, **Then** the upgrade is allowed; choosing Pro or Max again
   is refused (`already_active`).
5. **Given** a Pro account, **When** it opens the plans page, **Then** every plan is shown but only an upgrade can be
   bought; downgrades stay with the provider (Play's plan change, or cancelling the Xendit/Dodo plan).

### User Story 3 - Spend the plan's quota (Priority: P2)

A Max account uses Sora heavily: its period's budget is ten times Pro's, counted the same way (real OpenRouter,
Groq and Tavily costs). A referral bonus adds 50% to the holder's current plan.

**Why this priority**: the point of the higher prices is the higher budget; charging Max at Pro's budget would be
wrong.

**Independent Test**: with `QUOTA_USD=4.82`, a Max account with $4.82 of usage reports 10%, and Ultra 5%; a bonus
holder sees the budget rise by half.

**Acceptance Scenarios**:

1. **Given** a Max account, **When** it has used a tenth of Pro's budget, **Then** `/quota` reports 10%.
2. **Given** a bonus holder on Pro, **When** the bonus runs, **Then** the period's budget is 1.5× Pro's; on Free, 45
   messages a day instead of 30.
3. **Given** a used-up Max budget, **When** it calls the AI, **Then** the existing `quota_exceeded` refusal applies.
4. **Given** a closed subscription that ended, **When** the account signs in, **Then** it is on Free, not locked.

### User Story 4 - Pick a stronger model (Priority: P3)

A Max or Ultra account picks a stronger model in Settings; Pro and Free accounts never see the picker and their
calls always run on the default (or free) model, whatever the app asks for.

**Independent Test**: `POST /v1/openrouter/chat/completions` with a strong model as Max reaches the provider with
it; as Pro it reaches the provider with the default.

**Acceptance Scenarios**:

1. **Given** a Max or Ultra account, **When** Settings opens, **Then** a model row lists the configured models.
2. **Given** a Pro or Free account, **Then** no model row is shown.
3. **Given** any account, **When** it asks for a model its plan does not pay for, **Then** the proxy runs the plan's
   default instead.

### Edge Cases

- Provider not configured for a tier's product: that provider is unavailable for that tier, others still work.
- An upgrade bought while the old plan is still active: the new row wins (later expiry) and the old plan's quota no
  longer applies.
- A refunded (revoked) or past-due plan locks the app until it buys; it does not silently fall back to Free.
- The free day starts and ends at WIB midnight, like the quota's reset date.
- Two chats racing on the last free message: only one is allowed (the counter is incremented in one guarded
  statement).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The server MUST resolve a `free`, `pro`, `max` or `ultra` tier from the subscription's product, with
  Free for an account with no paid period and Pro for a team (`FREE_SUBS`) account.
- **FR-002**: An account with no subscription MUST NOT be locked; only `on_hold` and `revoked` subscriptions lock.
- **FR-003**: `GET /quota` MUST return `tingkat`, the remaining free messages (`batas_harian`), and the models the
  tier may run (`model`).
- **FR-004**: A paid tier's period budget MUST be `QUOTA_USD × price(tier) / price(pro)`; Max and Ultra prices are
  config (`TIER_MAX_USD`, `TIER_ULTRA_USD`).
- **FR-005**: A Free account MUST be limited to `FREE_MESSAGES_PER_DAY` chat messages and
  `FREE_AUDIO_MINUTES_PER_DAY` of speech per WIB day, with a `402 daily_limit` refusal (`jenis`, `reset`).
- **FR-006**: A Free account's chat MUST run on `FREE_MODEL`; a paid request MUST be rewritten to the tier's model
  (`STRONG_MODELS` for Max and Ultra).
- **FR-007**: Google integrations (installing and using) and automations MUST be refused with `402 tier_required`
  for Free; listing and uninstalling integrations stay open.
- **FR-008**: Checkout MUST take a tier (`tingkat`), refuse a plan at or below the current one, and store the tier
  with the checkout reference so the webhook applies it.
- **FR-009**: Play products `sora_bulanan`, `sora_max`, `sora_ultra`; Xendit plans and Dodo products per tier MUST be
  config, and an unconfigured provider per tier MUST be reported unavailable, never crash.
- **FR-010**: A referral bonus MUST add 50% to the holder's quota, or to the Free daily messages.
- **FR-011**: The app MUST show the plans page with the four plans side by side, the current one marked, and open it
  from the menu, profile and settings; a Free account sees a Pro badge on the automations and integrations rows.
- **FR-012**: A Free account MUST see the daily limit message with an action to the plans when it is refused.
- **FR-013**: Every user-facing string MUST exist in the four app languages (en, id, ja, pt).
- **FR-014**: Migration: existing active subscribers are Pro (their product is `sora_bulanan`), accounts without a
  paid period are Free. No account loses a paid period.

### Key Entities

- **Tier**: free / pro / max / ultra; its price per provider and the models it may run.
- **Daily usage**: per account and WIB day, the chat messages and speech seconds counted against the Free caps.
- **Bonus**: an account and the instant its +50% ends.
- **Checkout reference**: now also holds the tier the buyer chose.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of accounts without a paid period reach the app on every platform (no subscribe gate).
- **SC-002**: No Free account ever spends money on the AI (every chat runs on the free model; the speech cap bounds
  transcription).
- **SC-003**: A tier's budget is exactly proportional to its price within 0.1% (tested at 1×, 10× and 20×).
- **SC-004**: The 31st free message of a day is refused, and the same day's counters are never shared between
  accounts.
- **SC-005**: Every new screen and message appears in all four languages.

## Assumptions

- Prices: Pro is today's plan (`DODO_PLAN_USD`, default 10); Max 100 and Ultra 200 USD. Play's IDR prices are set in
  the Play Console and may differ; the quota follows the USD ratio, not the local price.
- Max and Ultra's stronger models are server config (`STRONG_MODELS`); the default list holds one model.
- Speech on Free runs through the configured Whisper model; the per-day cap bounds its cost.
- The referral feature itself does not exist yet: the server reads a bonus row (`bonuses`) that a future referral
  flow will write.
- Downgrades are the provider's own plan change (Play) or cancelling the Xendit/Dodo plan; the app only sells
  upgrades.
- Xendit/Dodo sandbox products are created by the owner; the repository ships ids and prices as config.