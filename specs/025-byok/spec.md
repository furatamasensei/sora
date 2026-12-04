# Feature Specification: Bring Your Own Key (BYOK)

**Feature Branch**: `025-byok`

**Created**: 2026-12-04

**Status**: Draft

**Input**: Sora currently runs every AI call on the server's own provider keys and charges it to the plan's quota. An
owner who already pays a provider (OpenRouter, OpenAI, Anthropic, Gemini, Groq, DeepSeek, Mistral, xAI) should be able
to store that key on their account, choose per capability (chat, speech-to-text, audio replies) which provider and
model Sora uses, and have those calls run on their own key, free of the quota, on every device, the web app and the
server's automations. Keys must never reach a client, must never be logged, and a capability without a BYOK choice
keeps using Sora's metered path.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Store a provider key (Priority: P1)

A signed-in owner opens Settings > "Kunci API sendiri", picks a provider, pastes the key and saves. The server checks
the key with one cheap call (list models) before accepting it, seals it per account, and answers with the provider
name and the key's last four characters only. The key is deletable and never shown again.

**Why this priority**: without a stored, validated key nothing else in the feature works.

**Independent Test**: `POST /keys` with a mocked provider's model list saves the key; `GET /keys` returns provider,
last-4 and status but never the secret; a wrong key answers `400 invalid_api_key` and stores nothing.

**Acceptance Scenarios**:

1. **Given** a signed-in account with no key, **When** a valid key is saved for OpenAI, **Then** `GET /keys` lists
   OpenAI with its last four characters and `status: "ok"`, and the database row holds only sealed bytes.
2. **Given** a key that the provider rejects, **When** it is saved, **Then** the server answers `400
   invalid_api_key` and no row is written.
3. **Given** a saved key, **When** the owner deletes it, **Then** the row and its route choices disappear and the
   capability falls back to Sora's path.
4. **Given** any response, **Then** the full key never appears in a body, a log line, or an error.

### User Story 2 - Pick a provider and model per capability (Priority: P1)

The owner opens one key's capability sheet and chooses which saved provider serves chat, speech-to-text and audio
replies, then a model from that provider's own list (fetched once and cached). A capability left on "Sora" keeps the
metered path.

**Why this priority**: the whole point of storing the key is deciding where each call goes.

**Independent Test**: `PUT /keys/routes` with `{"kemampuan":"chat","provider":"openai","model":"gpt-4o-mini"}`
stores the route; `GET /keys/openai/models` returns the provider's cached list; a provider without a saved key or a
capability it cannot serve is refused.

**Acceptance Scenarios**:

1. **Given** OpenAI saved, **When** the owner sets chat to `gpt-4o-mini`, **Then** `GET /keys` reports that route.
2. **Given** a provider that cannot transcribe (Anthropic), **When** it is chosen for speech-to-text, **Then** the
   server answers `400 invalid_capability`.
3. **Given** the route cleared, **Then** chat runs on Sora's path again.

### User Story 3 - Calls run on the owner's key, uncharged (Priority: P1)

A chat, transcription or audio reply whose capability is BYOK-backed reaches the chosen provider with the owner's key,
in that provider's own API shape (OpenAI-compatible passthrough, Anthropic Messages, Gemini generateContent), tools and
streaming included. The call is not charged to the quota and is recorded as BYOK with cost 0 to Sora. The account sees
Pro features (integrations, automations) even on Free.

**Why this priority**: this is the feature; without it the key is only stored data.

**Independent Test**: with a Free account and mocked providers, a chat on the BYOK route reaches the mocked provider
with the owner's key and requested model, `usage` stays 0 and the BYOK counter rises; a Free account with a chat
route may open automations.

**Acceptance Scenarios**:

1. **Given** a Free account over its daily messages, **When** its chat route is BYOK, **Then** the call succeeds
   (no `daily_limit`) and the period's charged usage does not move.
2. **Given** a chat route on Anthropic, **When** Sora sends tools and a streaming chat, **Then** the provider receives
   Messages API tool definitions and the app receives OpenAI-style chunks, tool calls included.
3. **Given** a chat route on Gemini, **When** Sora streams a chat, **Then** the provider receives generateContent and
   the app receives OpenAI-style chunks.
4. **Given** a capability with no BYOK route, **When** it is called, **Then** the existing metered path is used
   unchanged.
5. **Given** a Free account with a chat BYOK route, **When** it opens automations, **Then** the server allows it.
6. **Given** a tavily search or any non-AI call, **Then** BYOK never applies.

### User Story 4 - The app page (Priority: P2)

Settings shows the row on every tier. The page lists saved keys with provider, last-4 and status, an add sheet with a
provider picker and a masked field that validates on save, per-capability rows with provider and model pickers, and a
delete that asks first.

**Why this priority**: the server is useless to a person without a screen to reach it.

**Independent Test**: the widget test pumps the page from a repository snapshot and adds, edits, and deletes a key.

**Acceptance Scenarios**:

1. **Given** a Free account, **When** Settings opens, **Then** "Kunci API sendiri" is listed.
2. **Given** the page, **When** a key is typed and saved, **Then** the list shows provider and last four.
3. **Given** a saved key, **When** the owner taps it and picks a model, **Then** the route row shows that model.
4. **Given** delete, **Then** a confirmation is asked before the key leaves.

### Edge Cases

- A key revoked at the provider after saving: the call fails upstream; the proxy passes the provider's error through
  and the key's status shows as failing on the next validation (the page offers re-checking on save).
- A stored secret that no longer unseals: routes pointing at it fall back to Sora's path, never crash a call.
- A BYOK provider's models endpoint unreachable while saving: `502 provider_unreachable`, nothing stored.
- Streaming partial frames: the translator buffers a line across chunk boundaries, like `SseCost`.
- A BYOK capability requested on a locked (refunded) account: allowed, because the call costs Sora nothing.
- TTS and STT are only offered for providers that serve them (OpenAI, OpenRouter, Groq, Mistral for STT; OpenAI and
  OpenRouter for audio replies). Gemini's native audio is not offered (documented assumption).
- Two devices changing routes at once: last write wins, one row per capability.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The server MUST accept a key for openrouter, openai, anthropic, gemini, groq, deepseek, mistral and xai,
  validate it with one models-list call, seal it per account, and never return it to a client.
- **FR-002**: `GET /keys` MUST return each saved key as `{provider, akhir, status}`, the routes, and the provider
  catalog with the capabilities each provider serves.
- **FR-003**: `POST /keys` MUST answer `400 invalid_api_key` for a refused key and `502 provider_unreachable` when
  the provider cannot be reached.
- **FR-004**: `DELETE /keys/{provider}` MUST remove the key and every route that used it.
- **FR-005**: `PUT /keys/routes` MUST store one `{kemampuan, provider, model}` per capability, refusing a provider
  without a saved key or one that cannot serve the capability.
- **FR-006**: The proxy MUST resolve the request's capability (chat, stt, tts) and, when the account has a route, send
  the call to that provider with the owner's key, in the provider's API shape, before any quota or refusal check.
- **FR-007**: A BYOK call MUST NOT count to `usage`; it MUST be recorded in a per-day BYOK counter with cost 0.
- **FR-008**: A capability with no route MUST behave exactly as today (Sora's key, metered).
- **FR-009**: An account with a chat route MUST pass the paid-feature gate (integrations, automations) and see Pro in
  `/quota`, on Free.
- **FR-010**: The adapters MUST translate chat requests and replies both ways for Anthropic and Gemini, including
  tool definitions, tool calls and tool results, non-streamed and streamed.
- **FR-011**: The BYOK model MUST be the route's model when set, else the provider's own default (the requested
  model only on OpenRouter, whose ids Sora already sends), never the plan's model.
- **FR-012**: Keys MUST NOT be logged; no response, error or report may carry the secret.

### Key Entities

- **API key**: provider id, sealed secret, last four characters, status, updated time, owned by an account; at most
  one per provider.
- **Route**: capability, provider, model; at most one per capability per account.
- **BYOK usage**: account, WIB day, number of calls, USD charged to Sora (always 0).

## Success Criteria *(mandatory)*

- **SC-001**: A key saved and a chat route set make every chat from every device and from automations run on that key,
  proven by the mocked provider receiving the owner's key and model.
- **SC-002**: No BYOK call moves `usage` for a paid period; the BYOK counter rises by one per call.
- **SC-003**: No response body or report carries a stored secret (asserted over the key endpoints and the proxy).
- **SC-004**: Anthropic and Gemini round-trip a tool call and a streamed chat into OpenAI-shaped output.

## Clarifications

### Session 2026-12-04

- The route's model is authoritative; when it is empty the provider's own default runs (the requested model only on
  OpenRouter, whose ids Sora already sends), so a plan's model never leaks into a BYOK provider.
- A BYOK call is allowed on a locked (refunded) account as well: it costs Sora nothing.
- Server automations resolve the same chat route, so a scheduled run never falls back to Sora's key when the owner's
  is set.
- Gemini speech-to-text and text-to-speech, and Anthropic audio, are not offered: neither exposes a compatible
  endpoint; the capability sheets simply do not list them.
- `/quota` reports `pro` for a Free account with a chat route, because every screen gates the paid features from it.

## Assumptions

- The server's own key handling and `SETTINGS_KEY` sealing stay as they are; BYOK reuses `accounts::seal/open`.
- Provider base URLs are constants; tests override them with `UPSTREAM_BASE` (`{base}/{provider}/{path}`).
- Model lists come from each provider's models endpoint, cached in process for an hour.
- Gemini speech-to-text and text-to-speech, and Anthropic audio, are out of scope (no compatible endpoint).
- The app keeps sending `/v1/openrouter/...`; the proxy re-routes by capability, so no wire change is needed.
- Sentry: no request body or header is ever attached to an event, and the one provider report is a constant text, so a
  key cannot reach Sentry; a scrubber would only duplicate that guarantee.
