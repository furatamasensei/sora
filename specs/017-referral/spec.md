# Feature Specification: Referral with Extra Quota

**Feature Branch**: `017-referral`

**Created**: 2026-12-04

**Status**: Draft

**Input**: Every account gets a personal referral code to share. A new account may enter a friend's code once, within
seven days of signing up. When the invited friend starts their FIRST paid plan, both sides get +50% of the quota for
the current billing period; the inviter stacks at most three bonuses per period. The quota screen shows the bigger
allowance and says when a bonus is on.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Invite a friend (Priority: P1)

A Pro account opens Profile → "Ajak teman", sees a short personal code, copies it (or the invite text) and sends it to
a friend. The page says how many friends joined and how much bonus the account is carrying this period.

**Why this priority**: without a shareable code nobody can be invited; it is the whole entry point of the feature.

**Independent Test**: `GET /referral` for an account with no code creates and returns one six-character code; a second
call returns the same code; another account gets a different one.

**Acceptance Scenarios**:

1. **Given** an account that never opened the page, **When** it opens "Ajak teman", **Then** a code and the invite
   text are shown and the code can be copied.
2. **Given** the same account opening it again, **Then** the code is unchanged.
3. **Given** two friends on the page, **Then** each has a different code.

### User Story 2 - Enter a friend's code (Priority: P1)

A new account signs in, opens Profile → "Ajak teman" and types a friend's code. The app confirms the code is saved and
explains that the +50% starts with the first paid plan. It cannot be changed later, the account's own code is refused,
and after seven days the entry is closed.

**Why this priority**: the invited side must be able to bind to the inviter, or no reward can ever be granted.

**Independent Test**: account B redeems A's code (200); the same account trying again gets `already_referred`; A
trying A's code gets `own_referral_code`; an unknown code gets `invalid_referral_code`; an account created 8 days
ago gets `referral_expired`.

**Acceptance Scenarios**:

1. **Given** a three-day-old account, **When** it enters a valid friend code, **Then** the code is stored and the page
   shows it, with no further entry field.
2. **Given** an account that already entered a code, **When** it tries another, **Then** the server refuses
   (`already_referred`) and the app keeps showing the first one.
3. **Given** the inviter themselves, **When** they enter their own code, **Then** `own_referral_code` is returned.
4. **Given** an account older than seven days, **When** it tries to enter any code, **Then** `referral_expired` is
   returned and the page states the window has closed.

### User Story 3 - Both sides get +50% when the friend pays (Priority: P1)

The invited friend buys Pro (Play, Xendit or Dodo). As soon as the paid period is stored, the friend's own period
budget becomes 1.5× and the inviter's current period is 1.5× too. The usage row shows "Bonus referral +50%". A Free
inviter gets half again today's free messages instead.

**Why this priority**: it is the reward; without it the feature is only a code exchange.

**Independent Test**: B redeems A's code, B's Play purchase is verified with the mocked provider, then `GET /quota`
for A and B reports `bonus: 1` and the percent is measured against 1.5× the plan's budget.

**Acceptance Scenarios**:

1. **Given** a redeemed code and no payment yet, **When** both call `/quota`, **Then** `bonus` is 0.
2. **Given** the invited friend's first paid purchase, **Then** both quotas report `bonus: 1`, the paid percent is
   the share of 1.5× the budget, and the Free inviter has 45 messages instead of 30.
3. **Given** the same friend's purchase confirmed twice (client call and RTDN, or a webhook replay), **Then** the
   bonus is still one stack, never two.
4. **Given** an invitee who already has a bonus, **When** the period renews, **Then** the invitee gets no second
   referral bonus (a friend counts once).

### User Story 4 - The inviter's cap (Priority: P2)

An account that brought four paying friends this period carries +150%, not +200%. The fourth friend still counts as
joined; the next period starts the count over.

**Independent Test**: five invitees redeem and pay; the inviter's `bonus` is 3 while `teman` is 5, and `/quota`
percent is measured against 2.5× the plan's budget.

**Acceptance Scenarios**:

1. **Given** three rewarded friends this period, **When** a fourth pays, **Then** `bonus` stays 3 and the friend is
   listed as joined and paid.
2. **Given** a new paid period for the inviter, **When** a friend pays in it, **Then** the bonus starts from 1 again.

### Edge Cases

- An account whose first sign-in predates this release counts its seven days from its first sign-in after it.
- A bonus on a Free account ends at WIB midnight, like the Free day itself.
- The bonus never changes the price or the plan name, only the allowance.
- A bonus does not extend the speech cap (it is a cap, not a budget, exactly as in 024-subscription-tiers).
- A friend whose purchase is refunded keeps their bonus for the period already granted (no clawback).
- Two redemptions racing from one account: one wins, the other gets `already_referred`.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every account MUST have one six-character referral code, created on first use, never changed, and
  unique across accounts.
- **FR-002**: `GET /referral` MUST return the caller's code, the friends joined, the friends who paid, the active
  bonus percentage and whether the caller may still enter a code.
- **FR-003**: An account MUST be able to redeem one friend's code within seven days of its first sign-in, once.
- **FR-004**: Redemption MUST refuse the caller's own code, an unknown code, a second code, and an account older than
  seven days, each with a stable error code.
- **FR-005**: Redemption attempts MUST be rate limited per account.
- **FR-006**: The bonus MUST be granted only when the invited friend's first paid period is stored (Play
  verification, Play notification sync or an external payment webhook), and at most once per invited account.
- **FR-007**: The invited friend MUST get one +50% for the paid period that purchase opened.
- **FR-008**: The inviter MUST get one +50% for the period they are on when the friend pays (a Free day counts as
  one period), stacking at most three per period; extra rewarded friends still count.
- **FR-009**: `GET /quota` MUST report the active bonus and compute the percent against the enlarged allowance; the
  Free daily messages MUST be 1.5× per bonus.
- **FR-010**: The app MUST add a profile row that opens a referral page showing the code, a copy action, the joined
  and paid counts, and the bonus; the page MUST offer the code entry while the window is open.
- **FR-011**: The usage row MUST show the active referral bonus under the bar.
- **FR-012**: Every user-facing string MUST exist in the four app languages (en, id, ja, pt).
- **FR-013**: Every refusal code MUST be mapped to the user's language in the app and listed in
  `app/test/l10n/error_codes.md`.

### Key Entities

- **Referral code**: an account and its short, unique, human-friendly code.
- **Referral**: the invited account, its inviter, the code used, when, and when the reward was granted.
- **Bonus**: an account, the stacks (+50% each) and the instant the current period ends.
- **Account first seen**: the instant of an account's first sign-in, which starts the seven-day window.

## Success Criteria *(mandatory)*

- **SC-001**: 100% of accounts can reach their code, and no two accounts share one.
- **SC-002**: A second redemption is always refused; a rewarded friend never grants a second bonus.
- **SC-003**: At the cap, the inviter's allowance is exactly 2.5× the plan's budget and no more.
- **SC-004**: The quota percent for a bonus holder equals the used share of the enlarged budget (tested at 1, 2 and 3
  stacks).
- **SC-005**: Every new screen and message appears in all four languages.

## Assumptions

- The code is six characters from an alphabet without look-alikes (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`).
- "Account creation" is the first sign-in recorded by this release; existing accounts start their window then.
- The entry lives on the referral page (Profile → "Ajak teman"); onboarding gains no new step, which the brief
  allowed as an alternative.
- No share plugin is installed, so "share" is copying the localized invite text with the code.
- Bonus stacks are stored on the existing `bonuses` row (a new `stacks` column); a period change starts the
  count over because the period end is the row's `until`.
- A refunded or lapsed purchase keeps the bonus already granted for that period.
