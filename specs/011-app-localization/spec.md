# Feature Specification: App Localization and Coded Errors

**Feature Branch**: `011-app-localization`
**Created**: 2026-12-02
**Status**: Draft
**Input**: The app offers English (US), Japanese, Portuguese (Brazil) and Indonesian, with a language picker. The first launch follows the phone's language when supported, otherwise English (US). Every text the user sees is translated naturally, including onboarding voice clips recorded per language. The server returns every error in English with a stable error code, and the app shows it in the user's language by that code. Sora's AI replies are not translated. The platform's standard localization tooling is used, not a hand-rolled one, and nothing may be missed.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - The app speaks my language (Priority: P1)

A user whose phone is set to Japanese installs Sora. From the first screen (sign-in, onboarding, home, every page, dialog, message and notification), everything reads as natural Japanese written for this app, not as a word-for-word conversion. The same holds for English (US), Portuguese (Brazil) and Indonesian. A phone set to an unsupported language (e.g. German) gets English (US).

**Why this priority**: It is the feature: without it, nothing else is visible.

**Independent Test**: Set the phone to each of the four languages in turn and walk through sign-in, onboarding, home, chat, agenda, to-do, notes, finance, settings, profile and subscription. No text in another language appears, apart from the user's own content and Sora's replies.

**Acceptance Scenarios**:

1. **Given** the phone's language is one of the four, **When** the app starts for the first time, **Then** every screen is in that language.
2. **Given** the phone's language is not one of the four, **When** the app starts, **Then** it is in English (US).
3. **Given** any screen, **When** it shows dates, times, numbers or money, **Then** they use the conventions of the chosen language (e.g. date order, month names, decimal separators). Amounts keep their own currency.
4. **Given** text that depends on a count (e.g. "1 task" / "3 tasks"), **When** it is shown, **Then** it is grammatical in every language.

---

### User Story 2 - Choose the language myself (Priority: P1)

In Settings, a "Language" row shows the current language and lets the user pick one of: the phone's language (default), English (US), 日本語, Português (Brasil), Bahasa Indonesia. Each language name is written in that language. The change applies at once, without restarting, and is remembered on that device.

**Why this priority**: The owner asked for a picker, and users whose phone language differs from the one they want need it.

**Independent Test**: On an Indonesian phone, pick 日本語: the whole app switches immediately; close and reopen it and it is still Japanese. Pick "the phone's language": it returns to Indonesian.

**Acceptance Scenarios**:

1. **Given** the user picks a language, **When** they return to any screen, **Then** it is in that language with no restart.
2. **Given** a language was picked, **When** the app is closed and reopened, **Then** the choice is kept.
3. **Given** "the phone's language" is chosen, **When** the phone's language changes, **Then** the app follows it, or falls back to English (US) if unsupported.

---

### User Story 3 - Errors I can understand (Priority: P1)

Whenever something goes wrong on the server (Calendar not connected, subscription ended, quota used up, a file too large, the server unreachable), the user sees a short, helpful message in their own language. The server itself always answers in English with a stable code, so every error can be translated and logs stay readable.

**Why this priority**: The owner's explicit request: errors are English with codes on the server and translated in the app.

**Independent Test**: Trigger each server error (e.g. upload a file over the limit, use AI with an ended subscription). The app shows the matching translated message in each of the four languages. An error code the app does not know yet shows a generic message for its kind (e.g. "Something went wrong on our side, try again").

**Acceptance Scenarios**:

1. **Given** any error response from the server, **When** it reaches the app, **Then** it carries an English message and an error code.
2. **Given** an error code the app knows, **When** it is shown, **Then** the user sees its translation in the chosen language.
3. **Given** an unknown code or no code (e.g. a network failure), **When** it is shown, **Then** the user sees a generic translated message chosen by the kind of failure (offline, server problem, not allowed, not found), never raw English server text or a code.
4. **Given** an older app version still installed, **When** it receives the new error responses, **Then** its subscription and quota handling keep working.

---

### User Story 4 - Sora greets me in my language (Priority: P2)

Onboarding's spoken lines (welcome, each permission, voice setup, done) are recorded in each of the four languages. They play in the app's language.

**Why this priority**: Onboarding is spoken. Hearing Indonesian on a Japanese screen would break the experience, but the app still works without it.

**Independent Test**: With the app in Portuguese (Brazil), run onboarding: every spoken line is in Portuguese and matches the text on screen.

**Acceptance Scenarios**:

1. **Given** the app's language, **When** onboarding plays a line, **Then** the clip is in that language and says what the screen shows.
2. **Given** a clip missing for a language, **When** onboarding reaches it, **Then** the step works without sound rather than playing another language.

---

### Edge Cases

- Long translations (Portuguese and Indonesian run longer than English): no text is cut off or overflows on a small phone or at large text sizes.
- Japanese has no spaces, so line breaking and truncation still read well.
- User content (notes, task titles, chat messages) and Sora's replies are never translated or altered.
- Sora's AI replies keep following the language the user speaks, whatever the app language.
- Text Sora's tools put on screen as part of a reply (e.g. a place card's labels) is part of the AI's reply and stays in the AI's language.
- Android text shown while the app's interface is not running (notifications, the assistant overlay) uses the app's language too.
- A computer (desktop app) offers the same picker and languages.
- Switching language mid-session does not lose the open chat, drafts or scroll position.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The app MUST support English (US), Japanese, Portuguese (Brazil) and Indonesian for all of its own text.
- **FR-002**: On first launch the app MUST use the phone's (or computer's) language if supported, otherwise English (US).
- **FR-003**: Settings MUST offer a language choice: the device's language (default), or one of the four languages, each named in its own language. The choice MUST apply immediately and persist on the device.
- **FR-004**: Every user-visible text the app itself writes MUST come from the translation catalogue, with no hard-coded user text. This covers screens, dialogs, buttons, snackbars, empty states, tooltips, accessibility labels, notifications, Android native text and permission explanations.
- **FR-005**: An automated check MUST fail when hard-coded user text is added to the app outside the translation catalogue. Every key MUST exist in all four languages.
- **FR-006**: Dates, times, numbers, plurals and money MUST be formatted per the chosen language.
- **FR-007**: Translations MUST read naturally, as written by a native speaker for a consumer app, with consistent terms per language (e.g. one word for "task", "note", "subscription"), in a friendly, informal register matching the current Indonesian tone. Japanese uses polite but warm です/ます style. Product names (Sora, Google Calendar, Gmail) stay untranslated.
- **FR-008**: Every error the server returns MUST carry an English message and a stable error code. Every code MUST be listed with its meaning.
- **FR-009**: The app MUST show server errors by code in the chosen language, with a generic translated fallback chosen by the kind of failure when the code is unknown or absent. It MUST never show raw server text or codes to the user.
- **FR-010**: Server responses MUST stay compatible with app versions already installed (their subscription and quota detection).
- **FR-011**: Onboarding voice clips MUST exist for each language and play in the app's language. A missing clip MUST degrade to silence, never to another language.
- **FR-012**: Sora's AI replies and the user's own content MUST NOT be translated or altered by this feature.

### Key Entities

- **Language choice**: device-local; one of "device", en-US, ja, pt-BR, id.
- **Translation catalogue**: every user-visible app text by key, in four languages, with plural and placeholder rules.
- **Error code**: stable identifier, HTTP status, English message, and the user-facing meaning that translators work from.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of the app's own user-visible text appears in the chosen language in a full walk-through of every screen in each language. Zero leftover strings in another language.
- **SC-002**: 100% of server error responses carry a code, and 100% of listed codes have a translation in all four languages.
- **SC-003**: Switching language takes effect on the visible screen in under 1 second, without a restart.
- **SC-004**: A native speaker of each language reviewing the main flows rates the text as natural. No phrase is flagged as machine-like or wrong.
- **SC-005**: No text overflows or is clipped on a 360-dp-wide phone at the largest system text size, in any language.

## Assumptions

- Translations for Japanese and Portuguese (Brazil) are written in-house from the Indonesian and English source. A native-speaker review before release is recommended but outside this feature.
- Indonesian remains the tone reference. English (US) becomes the source language of the catalogue.
- The language choice is per device, not synced across devices, like the theme today.
- Error texts of third parties shown inside their own screens (Google sign-in, Play billing) follow those services' language and are out of scope.
- Onboarding clips are produced with the same paid voice service as today. Its cost is checked with one sample before producing all clips.
- The glasses remain hidden. Their screens are translated if they are reachable from the app, but they are not tested in this feature.
