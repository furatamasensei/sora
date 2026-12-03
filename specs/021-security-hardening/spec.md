# Feature Specification: Security hardening (pinning, CORS, app and server)

**Feature Branch**: `feat/security`

**Created**: 2026-12-03

**Status**: Draft

**Input**: User description: "SSL pinning for the Sorarin host, CORS from config, Android release hardening, server
hardening (headers, rate limits, input limits, per-account authorization, constant-time secrets), secrets and
dependency audit"

## Clarifications

### Session 2026-12-03

- Q: How strict should the certificate pin be? → A: Pin the issuing CA's SPKI plus one backup CA (the CA-family
  root), never the leaf, so the platform's certificate rotation does not break installed apps.
- Q: Which clients get pinning? → A: The Flutter app's HTTP client and the Rust core's HTTP client (used by the
  desktop assistant and the phone hub). Plain-HTTP local development against `SORARIN_SERVER` is never pinned.
- Q: Do cross-origin browser calls carry cookies? → A: No. Sessions are bearer tokens, so credentials are off and
  CORS only lists the web origins the owner configures.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A rogue certificate cannot read the account's traffic (Priority: P1)

Someone on the same network (or a proxy installed on the device) presents a certificate signed by a CA the device
trusts. The app must refuse to talk to the server instead of handing over the session token and the user's data.

**Why this priority**: The session token is a month-long credential; one accepted rogue certificate exposes the whole
account. This is the single highest-value control in this feature.

**Independent Test**: Run the pin matcher against the server's real chain (accepts) and against a certificate issued
by a different CA (rejects); connect the app with an extra trusted root installed and confirm the call fails.

**Acceptance Scenarios**:

1. **Given** the real Sorarin server, **When** the app calls any route, **Then** the call succeeds.
2. **Given** a machine-in-the-middle certificate from an unrelated CA, **When** the app calls the server, **Then**
   the connection is refused and no request body or session token is sent.
3. **Given** a build pointed at `http://127.0.0.1:8080`, **When** it calls the server, **Then** pinning is not
   applied and the local server works.
4. **Given** the documented pin set, **When** the CA rotates to a new intermediate under the same root, **Then**
   installed apps keep working through the backup pin.

---

### User Story 2 - The web app can call the API; other sites cannot (Priority: P2)

The owner runs the web client on their own origins. The browser must be allowed to call the API with a bearer token
from those origins and from nowhere else.

**Why this priority**: Without CORS the web client cannot work at all; a wildcard origin would let any site drive the
API with a stolen token.

**Independent Test**: Preflight from a configured origin returns that origin and allows `Authorization`; the same
preflight from an unlisted origin returns no CORS grant; a normal API response carries the security headers.

**Acceptance Scenarios**:

1. **Given** `WEB_ORIGINS=https://app.example.com`, **When** the browser preflights `POST /auth/google`, **Then**
   the response allows that origin, the method and the `Authorization`/`Content-Type` headers, and the preflight is
   cacheable.
2. **Given** the same configuration, **When** `https://evil.example` preflights, **Then** no
   `Access-Control-Allow-Origin` comes back.
3. **Given** the dev flag, **When** `http://localhost:5173` calls the API, **Then** it is allowed; without the flag it
   is not.

---

### User Story 3 - A release build is hardened (Priority: P2)

The shipped Android app must not expose debug metadata, accept cleartext traffic, back up secure storage, or let
another app screenshot sensitive screens.

**Why this priority**: Release-only protections are cheap and remove whole classes of local attacks; they must not
change how the app behaves for its owner.

**Independent Test**: Inspect the release manifest and the merged network security config; confirm minification is on,
cleartext is refused outside the dev hosts, backups are off, and the sensitive screens set `FLAG_SECURE`.

**Acceptance Scenarios**:

1. **Given** a release build, **When** the manifest is inspected, **Then** only components that must be exported are
   exported and cleartext traffic is blocked.
2. **Given** the secret vault / payment QR screen, **When** it is open, **Then** screenshots and the recent-apps
   thumbnail are blank.
3. **Given** a debug build, **When** the app talks to `127.0.0.1`/`10.0.2.2`, **Then** cleartext still works.

---

### User Story 4 - The server resists brute force and cross-account access (Priority: P1)

Repeated guesses at login, pair codes and QR codes must be throttled, oversized bodies rejected, and one account must
never read or write another account's data.

**Why this priority**: The server is the only thing between the internet and every user's notes, finance, calendar and
devices.

**Independent Test**: Exceed each auth limit and get 429; send an oversized auth body and get 413; for every store,
account B's read of account A's data is empty/404 and A's data survives.

**Acceptance Scenarios**:

1. **Given** N+1 pair-code guesses in a minute from one client, **When** the last one arrives, **Then** it is 429 with
   `Retry-After`.
2. **Given** account A has saved memos, notes, finance, agenda, sessions, settings, devices and an attachment,
   **When** account B reads or deletes them by their identifiers, **Then** B sees nothing of A's and A's data is
   unchanged.
3. **Given** an HTML-capable client, **When** any response arrives, **Then** it carries HSTS, `nosniff`,
   `no-referrer`, `frame-ancestors 'none'` and a default-deny CSP.
4. **Given** a secret compared by the server, **When** the comparison runs, **Then** it takes the same time whether
   the prefix matches or not.

---

### User Story 5 - No shipped or committed secrets, and a recorded audit (Priority: P3)

Provider keys must not ship in the app when a server proxy already fronts that provider, and the repo must not carry
committed credentials.

**Why this priority**: A key in an APK is public; the proxy limits blast radius. The audit records what was found and
what was deliberately left.

**Independent Test**: Read `specs/021-security-hardening/findings.md`; confirm every provider key shipped by the app
is listed with a decision, and committed-secret scan results are recorded.

**Acceptance Scenarios**:

1. **Given** the app's build-time environment, **When** the audit runs, **Then** every provider key it ships is listed
   and each is either proxied already or reported as still shipped.
2. **Given** both repositories' tracked files and CI workflows, **When** they are scanned, **Then** no live credential
   is committed (or each finding is reported without its value).

### Edge Cases

- A device whose clock is far off: pinning and rate limits must not depend on the client clock.
- A CA rotation that removes the currently pinned intermediate: the backup pin keeps installed apps working until an
  app update ships the new pins.
- Pinning expiry: the pinned root certificate has a validity end; the rotation document names the date and the steps.
- The local dev server over plain HTTP and over HTTPS with a self-signed certificate.
- Requests to the AI providers and other third-party hosts from the same client must keep working: only the Sorarin
  host is pinned.
- A preflight for an unlisted origin must not leak whether an account exists.
- A webhook (Play RTDN) never sends an `Origin`; CORS must not affect it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The Flutter app MUST only trust, for the deployed Sorarin host, certificate chains that end in the
  pinned CA family (issuing intermediate + backup CA), while continuing to verify the hostname, validity and
  signature normally.
- **FR-002**: The Rust core HTTP client MUST apply the same pin set to requests whose URL is the deployed Sorarin
  host, and MUST leave every other host on the platform trust store.
- **FR-003**: Pin sets MUST be expressed as base64 SHA-256 SPKI values, with a documented rotation procedure and a
  unit test proving the embedded certificates match the documented pins.
- **FR-004**: Plain-HTTP and localhost development endpoints MUST never be pinned.
- **FR-005**: The server MUST allow cross-origin calls only from origins configured in `WEB_ORIGINS`, plus
  `http://localhost:*`/`http://127.0.0.1:*` when the dev flag is set, with preflight caching, the methods and headers
  the app uses, and no credentials.
- **FR-006**: The server MUST send HSTS, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`,
  `X-Frame-Options: DENY` and a default-deny CSP on every response.
- **FR-007**: The server MUST rate-limit sign-in, QR create/poll/approve, pair-code creation and device claim, per
  client (IP for anonymous callers, account once authenticated), answering 429 with `Retry-After`.
- **FR-008**: The server MUST reject oversized bodies on the authentication routes with the framework's 413.
- **FR-009**: Every per-account store MUST scope reads and writes to the authenticated account; a test per store must
  prove one account cannot read or modify another's data.
- **FR-010**: The server MUST compare user-supplied secrets in constant time.
- **FR-011**: The server MUST NOT log or report session tokens, provider keys or full request bodies.
- **FR-012**: The Android release build MUST enable R8 minification and resource shrinking with keep rules for the
  runtime, MUST block cleartext traffic (debug builds may allow the local dev hosts), MUST disable backups, and MUST
  mark sensitive screens `FLAG_SECURE`.
- **FR-013**: The Android manifest MUST export only the components that the OS or a plugin requires.
- **FR-014**: The audit MUST record committed-secret findings (without values), which provider keys the app ships,
  the session-token lifetime/rotation review and the dependency-audit result in
  `specs/021-security-hardening/findings.md`.

### Key Entities

- **Pin set**: the base64 SHA-256 SPKI hashes of the issuing CA and the backup CA, plus the CA certificates used as
  trust anchors.
- **Web origin**: an origin string allowed to call the API from a browser.
- **Session token**: an encrypted, expiring credential identifying an account or a paired device.
- **Rate-limit bucket**: a named counter keyed by client (IP or account) with a limit and a window.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A call to the deployed server through a certificate from an unrelated CA fails 100% of the time, while
  a normal call succeeds and app startup time is unchanged within noise.
- **SC-002**: Preflights from configured origins succeed and from any unlisted origin fail, verified by tests.
- **SC-003**: Brute-forcing a pair code is limited to the configured attempts per minute per client, verified by a
  test that gets 429 on the attempt after the limit.
- **SC-004**: For each of the per-account stores, account B's attempt to read or delete account A's data yields
  nothing in automated tests (100% of stores covered).
- **SC-005**: Every scanned repository file and CI workflow is free of live credentials, or each finding is listed in
  the audit with its remediation.

## Assumptions

- The deployed server is fronted by the Microsoft/DigiCert CA family observed at the time of writing; the pins and the
  CA certificates live in the repo and are rotated by an app update.
- The web client is served from origins the owner sets in `WEB_ORIGINS`; there is no public wildcard origin.
- Bearer tokens are the only credential, so CORS credentials stay off.
- Provider keys that already have a server proxy are removed from the app only where the proxy accepts that provider;
  the rest are reported.
- No new paid service is used; audits use free/local tooling.
- Tests are written but executed by the integrator, not by the implementing subagents.
