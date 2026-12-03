# Feature Specification: Sora on the web (Flutter web, server-side brain)

**Feature Branch**: `feat/web`

**Created**: 2026-12-04

**Status**: Draft

**Input**: A Flutter web build of the same app: text chat, agenda, to-do, notes, finance, settings,
subscription/payments, sign-in with Google (web). No voice, no wake word, no devices. Sora's brain runs on the
server through one shared agent module, exposed as an authenticated streaming chat endpoint. Hosted on Cloudflare
Pages.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in and chat in a browser (Priority: P1)

Someone opens Sora in a browser tab, signs in with Google, and types a message. Sora answers in text, using their
own agenda, to-do, notes and money when the question needs them. Nothing is installed and no key lives in the page.

**Why this priority**: without this there is no web product at all.

**Independent Test**: with the provider mocked, `POST /chat` returns the app's chat events (`start`, `activity`,
`part`, `done`) and the browser shows the answer; a locked account is refused with the app's own refusal code.

**Acceptance Scenarios**:

1. **Given** a signed-in browser and an active subscription, **When** a message is sent, **Then** the reply arrives
   as the same chat events the phone's hub sends, and the page renders it like the phone's chat.
2. **Given** a question about their own data, **When** Sora needs it, **Then** she calls a tool on the server and
   the page shows the activity line in the owner's language.
3. **Given** no active subscription, **Then** the chat is refused with `subscription_inactive` and the page says so.
4. **Given** a fresh browser profile, **Then** onboarding runs without any voice step and lands on the chat.

### User Story 2 - The account's pages work as they do on a computer (Priority: P2)

Agenda, to-do, notes, finance, automations, memory and settings read and write the same server documents.

**Why this priority**: chat alone is a demo; the data is the product.

**Independent Test**: open each page in the web build, with the API stubbed, and see the cached data at once with
no loading spinner (the same cubits and repositories as the computer build).

**Acceptance Scenarios**:

1. **Given** a page opened on the web, **Then** it draws from the repository snapshot first and refreshes behind it.
2. **Given** a write on the web, **Then** the phone sees it after its next read (the same `/memos`, `/notes`,
   `/agenda`, `/finance` documents).

### User Story 3 - Pay and manage the account from the web (Priority: P3)

The subscribe page offers Xendit/Dodo as it already does on a computer; Play stays Android's.

**Independent Test**: the subscribe page on the web shows both providers and opens the hosted checkout.

## Requirements *(mandatory)*

- **FR-001**: One authenticated `POST /chat` on the server runs a turn with the shared agent module (the same
  tools, metering and refusal lines as a scheduled automation) and answers as server-sent events.
- **FR-002**: The automation's turn keeps its behaviour (six steps, 700 tokens, 2000-character summary, the same
  system prompt and tools) after the extraction.
- **FR-003**: The web build never imports `dart:io`, rinf, or a plugin that needs a native side; the platform is
  chosen by conditional exports.
- **FR-004**: The chat page works on the web without a voice mode, a microphone, an attachment or a device list.
- **FR-005**: Google sign-in on the web uses Google Identity Services with the existing web client id.
- **FR-006**: The build and deploy steps are in the repo (Cloudflare Pages config included) and documented.
- No secret is put in the page; the provider key stays on the server.

**Assumptions** (chosen where the brief was silent, conventional option):
- The web chat keeps its conversation in the tab; stored conversations stay the phone's for now.
- Attachments and voice are hidden on the web rather than half-working.
- The reply is delivered as one SSE body rather than token-by-token: a browser's XHR buffers the stream, so the
  frames arrive together anyway (see research R3).

## Out of scope

Voice, wake word, glasses, pairing, devices, Play Billing, the desktop window chrome, push notifications.