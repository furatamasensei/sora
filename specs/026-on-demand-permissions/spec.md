# Feature Specification: Short Onboarding, Permissions When Needed

**Feature Branch**: `026-on-demand-permissions`
**Created**: 2026-12-04
**Status**: Draft
**Input**: User description: "Shorter onboarding with permissions asked when needed. Onboarding on Android becomes only welcome -> done. Every permission is asked only when the user does something that needs it, after a full-screen explanation page that reuses the onboarding's look. Refused: the action stops and Sora says why. The voiceprint is offered the first time voice mode is used. The default-assistant offer moves to Settings. Users complained the onboarding is too long."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Start using Sora in two screens (Priority: P1)

A new user signs in and sees a welcome screen, then a done screen, then the chat. No permission, assistant or voice
recording steps come in between. They can type to Sora right away and get answers.

**Why this priority**: users complained the onboarding is too long (up to 12 screens on a phone); this is the
complaint itself.

**Independent Test**: sign in as a brand-new user on a phone with no permissions granted; count the screens before
the chat and send a typed message.

**Acceptance Scenarios**:

1. **Given** a brand-new user on a phone, **When** they finish signing in, **Then** they see only the welcome and
   done screens before the chat.
2. **Given** that user in the chat with no permission granted, **When** they type a message, **Then** Sora answers it.
3. **Given** a user who already finished the old, longer onboarding, **When** they update the app, **Then** they are
   not shown the onboarding again.

---

### User Story 2 - A permission is asked when the action needs it (Priority: P1)

The user does something that needs a permission: taps voice mode (microphone), asks Sora to call someone (phone and
contacts), asks where they are or for directions (location), asks Sora to read their messages (notification access),
asks for a reminder (notifications), connects Google Calendar (calendar), or an action that opens another app from
the background (display over other apps). Before the phone's own permission dialog, a full-screen page in the
onboarding's look explains in plain words why Sora needs it (the orb takes the permission's shape and Sora says it),
with "Allow" and "Not now".

**Why this priority**: removing permission steps from the onboarding only works if each permission is still
obtained, with its reason, at the moment it is useful.

**Independent Test**: with all permissions refused, trigger each action once; each shows its explanation page, then
the system dialog, and the action continues after "Allow".

**Acceptance Scenarios**:

1. **Given** the microphone is not granted, **When** the user taps voice mode, **Then** the microphone explanation
   page is shown, and after "Allow" and the system dialog's approval voice mode starts.
2. **Given** phone and contacts are not granted, **When** the user asks Sora to call a contact, **Then** the
   explanation page names both, and after approval the call is placed.
3. **Given** a permission is already granted, **When** its action is used, **Then** no explanation page or dialog is
   shown.
4. **Given** an explanation page is shown, **When** the user taps "Not now", **Then** no system dialog appears and
   the action stops (User Story 3).

---

### User Story 3 - Refusing tells the user why and how to change it (Priority: P2)

The user taps "Not now" or refuses the system dialog. The action that needed the permission does not happen; Sora
says in the chat, in plain words, that it could not do it without that permission and that it can be allowed in
Devices & permissions. Nothing else stops working.

**Why this priority**: a refusal must never look like Sora ignoring the user or breaking.

**Independent Test**: refuse the microphone from voice mode and refuse phone access from a call request; check the
chat explains each and typed chat keeps working.

**Acceptance Scenarios**:

1. **Given** the user refused the microphone, **When** voice mode was the action, **Then** the chat stays in text
   mode and shows why.
2. **Given** a tool Sora runs needs a refused permission, **When** it runs, **Then** Sora's reply says it could not
   do it without that permission and where to allow it.
3. **Given** the system no longer shows its dialog (refused permanently), **When** the action is used again,
   **Then** the explanation page offers to open the phone's settings for Sora instead of a dialog that never appears.

---

### User Story 4 - Voice recording offered on first voice use (Priority: P2)

The first time the user uses voice mode (after the microphone is granted), Sora offers to learn their voice so it
answers only them. They can record now or skip. Recording stays available in Settings.

**Why this priority**: the voiceprint protects the owner's privacy but no longer belongs in the first-run flow.

**Independent Test**: as a new user, start voice mode for the first time; the offer appears once; skip it; start voice
mode again and it does not reappear; record it later from Settings.

**Acceptance Scenarios**:

1. **Given** no voiceprint and voice mode used for the first time, **When** the microphone is granted, **Then** the
   recording offer is shown before listening starts.
2. **Given** the user skipped the offer, **When** they use voice mode again, **Then** it is not offered again.
3. **Given** an account that already has a voiceprint (from another device), **When** voice mode is first used,
   **Then** no offer is shown.

---

### User Story 5 - Default assistant offered from Settings (Priority: P3)

Making Sora the phone's assistant (the system gesture) is no longer an onboarding step. It is offered in Settings,
with the same explanation the onboarding used.

**Why this priority**: useful but optional; it moves, it is not removed.

**Independent Test**: as a new user, open Settings and make Sora the phone's assistant from there.

**Acceptance Scenarios**:

1. **Given** Sora is not the phone's assistant, **When** the user opens Settings, **Then** an entry offers it and
   opens the phone's assistant setting.

### Edge Cases

- An action needs a permission while the app is in the background or the screen is off (a scheduled automation, the
  assistant card): no page can be shown, so the action stops and Sora's reply says which permission is missing.
- Two permissions needed by one action: one explanation page names both; the action continues only if every needed
  permission is granted.
- The user revokes a permission in the phone's settings while Sora runs: the next action that needs it asks again.
- Voice mode in a browser (web app): no microphone flow is shown there.
- A computer: the operating system asks for the microphone itself; no explanation page is added there.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: On a phone, the first-run onboarding MUST consist of the welcome and done screens only.
- **FR-002**: Sora MUST answer typed messages with no permission granted.
- **FR-003**: Each permission (microphone, location, notifications, notification access, contacts, phone, display over
  other apps, calendar) MUST be requested only when an action that needs it is used.
- **FR-004**: Before each system permission dialog, the app MUST show a full-screen explanation page in the
  onboarding's look stating why the permission is needed, with "Allow" and "Not now".
- **FR-005**: An action MUST continue automatically once its permissions are granted, without the user repeating it.
- **FR-006**: When a needed permission is refused, the action MUST stop and the user MUST be told, in plain words,
  why and where to allow it later.
- **FR-007**: When the system will no longer show a permission dialog, the explanation page MUST offer to open the
  phone's settings for Sora.
- **FR-008**: The voice recording offer MUST appear the first time voice mode is used without a voiceprint, MUST be
  skippable, MUST not repeat after a skip, and recording MUST remain available in Settings.
- **FR-009**: The default-assistant offer MUST be available in Settings and MUST NOT be an onboarding step.
- **FR-010**: Users who completed the previous onboarding MUST NOT see the onboarding again.
- **FR-011**: The Devices & permissions page MUST keep listing every permission with its state and a way to grant it.
- **FR-012**: All new texts MUST be available in every language the app ships (Indonesian, English, Japanese,
  Portuguese), in everyday words.

### Key Entities

- **Permission need**: an action and the permissions it requires, with the explanation shown for them.
- **Voice offer state**: whether the first-voice-use recording offer was already shown or skipped for this install.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new phone user reaches the chat in at most 2 onboarding screens (from up to 12).
- **SC-002**: A new user can send a typed message and receive a reply within 30 seconds of finishing sign-in, with no
  permission granted.
- **SC-003**: Every permission-gated action, when its permission is missing, shows its explanation before any system
  dialog in 100% of the tested cases (one test per permission).
- **SC-004**: Every refusal leaves a visible reason in the chat or on screen in 100% of the tested cases; no action
  fails silently.
- **SC-005**: Fewer onboarding complaints from users after release (qualitative, from user feedback).

## Assumptions

- The brain already runs without the microphone (done earlier in this branch), so typed chat needs no permission.
- The onboarding's existing spoken clips and orb shapes per permission are reused for the explanation pages; no new
  voice clips are recorded for existing permissions. A permission without a clip shows text only.
- "First voice use" is tracked per install; an account voiceprint from another device counts as recorded.
- The web app and computers keep their current flows apart from removing steps that no longer apply.
- Tools Sora runs in the foreground can show the explanation page and wait for the answer; in the background they
  cannot (Edge Cases).
