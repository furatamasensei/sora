# Feature Specification: Dodo-Only Payments on Web and Desktop

**Feature Branch**: `041-dodo-only-payments`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description: "Drop Xendit as a payment provider. Dodo Payments (USD, card, auto-renewing) is the only payment provider for web and desktop subscriptions (Pro, Max, Ultra); Android stays Google Play only. Remove everything that exists only for Xendit: the Xendit subscription checkout, the /payments/xendit/webhook route, XENDIT_* config, the xendit subscription source handling, and the QRIS one-time credit packs (the Credits page and its server orders), since extra AI credit packs are not a product. The subscribe page on web/desktop no longer picks a provider by language; it always uses Dodo. Spans the sora app (Flutter, desktop + web) and the sorarin server (Rust), plus docs (play-billing-setup.md, sorarin README)."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Subscribe on web or desktop with one checkout (Priority: P1)

A person on the web app or the desktop app opens the subscribe page, picks Pro, Max or Ultra, and pays through
Dodo's hosted checkout by card in USD. There is no provider choice to make, whatever the device language.

**Why this priority**: it is the only way to pay outside Android; everything else in this feature is removal.

**Independent Test**: with Dodo's checkout mocked, open the subscribe page in Indonesian and in English, pick a
plan, and confirm both open the Dodo checkout for that plan; a Dodo activation webhook makes the plan active.

**Acceptance Scenarios**:

1. **Given** the device language is Indonesian, **When** the person opens the subscribe page, **Then** no
   provider selector is shown and the plans are priced in USD through Dodo.
2. **Given** any plan is picked, **When** the person continues, **Then** the Dodo checkout for that plan opens.
3. **Given** Dodo is not configured on the server, **When** the subscribe page opens, **Then** it says
   subscribing is unavailable instead of showing a checkout that fails.

---

### User Story 2 - No trace of Xendit or credit packs (Priority: P2)

Nobody sees or can reach Xendit, QRIS or extra AI credit packs anywhere: no Credits page, no entry to it, no
Xendit wording, and the server no longer offers or accepts anything for them.

**Why this priority**: removes a second provider's upkeep (webhooks, plans, refunds, tax) and a product that does
not exist.

**Independent Test**: search the app's screens and the server's endpoints: the Credits page and its entry
points are gone, and the Xendit webhook and checkout endpoints answer as unknown routes.

**Acceptance Scenarios**:

1. **Given** the profile or subscription screens, **When** the person looks for credit packs, **Then** there is
   no Credits page or link to one.
2. **Given** a request to the former Xendit webhook or checkout, **When** it reaches the server, **Then** it is
   not found and changes nothing.
3. **Given** a Dodo subscriber, **When** they open the profile, **Then** "Kelola langganan" still lets them
   manage it.

---

### User Story 3 - One plan, every device, billed once (Priority: P1)

A Dodo subscriber uses the Android app with every benefit, and a Google Play subscriber uses web and desktop the
same way. The plans page on the other platform says where the plan is billed and offers no purchase, so nobody is
billed twice (as Claude does).

**Acceptance Scenarios**:

1. **Given** an active Dodo plan, **When** the plans page opens on Android, **Then** it says the plan is billed on
   the web and is changed there, and no card can buy.
2. **Given** an active Google Play plan, **When** the plans page opens on web or desktop, **Then** it says the plan
   is billed through Google Play, and no card can buy; the server refuses a Dodo checkout for it, upgrades included.
3. **Given** the plan is billed on the same platform, **Then** the page behaves as before.

### Edge Cases

- A stored subscription whose source is Xendit (only possible from testing; production never had Xendit keys):
  the account falls back to the Free plan rules like any account without an active paid period.
- Android: unchanged, still Google Play only, and still shows no web/desktop payment option.
- Dodo webhook with a wrong or stale signature: rejected, nothing applied (unchanged behaviour).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The web and desktop subscribe page MUST offer Dodo as the only payment method, for Pro, Max and
  Ultra, with no language-based provider choice.
- **FR-002**: The server MUST stop offering a Xendit subscription checkout and MUST NOT expose a Xendit webhook.
- **FR-003**: The server MUST stop offering one-time credit packs and QRIS orders; the app MUST NOT show a
  Credits page or any entry to it.
- **FR-004**: The server MUST NOT read any Xendit setting; it MUST start and serve normally with none set.
- **FR-005**: Subscription sources MUST be only Google Play and Dodo.
- **FR-006**: Dodo subscriptions MUST keep working exactly as before: checkout, webhooks, plan changes and
  "Kelola langganan".
- **FR-007**: User-facing text MUST NOT mention Xendit, QRIS or credit packs, in every app language.
- **FR-008**: Setup docs (billing setup, server README) MUST describe Dodo as the only web/desktop provider and
  list no Xendit settings.

### Key Entities

- **Subscription source**: who bills a subscription; now only Google Play or Dodo.
- **Plan price**: each paid plan has one USD price and one Dodo product; no IDR price remains.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A person on web or desktop reaches the Dodo checkout for a chosen plan in at most 2 taps from the
  subscribe page, in every app language.
- **SC-002**: 0 occurrences of Xendit, QRIS or credit packs remain in the app's screens, its translations, the
  server's endpoints and its settings.
- **SC-003**: The server starts with no Xendit setting present, and the existing Dodo and Play subscription tests
  still pass.
- **SC-004**: One payment provider remains to configure, monitor and reconcile for web and desktop (was two).

## Assumptions

- No real customer ever paid through Xendit: the production server never had Xendit keys, so no migration of
  live Xendit subscriptions or credit balances is needed.
- Stored rows or columns used only by credit packs may stay in the database untouched if removing them would need
  a destructive migration; the code simply stops using them.
- Dodo's USD prices already configured for Pro, Max and Ultra stay as they are.
- Older specs (020, 022, 024, 017) are history and are not rewritten.
