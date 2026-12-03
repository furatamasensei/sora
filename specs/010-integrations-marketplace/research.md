# Research: Integrations Marketplace

## D1. One Google grant per account, plus an installed-tool set

**Decision**: The server keeps exactly one sealed grant per account: refresh token, granted scopes, Google account
email, the id of Sora's Drive folder, and the set of installed tool ids. Installing a tool trades a server auth code and
merges its scope into that grant and adds the id; uninstalling removes the id and, when no installed tool is left,
revokes the grant at Google (`POST https://oauth2.googleapis.com/revoke`) and deletes it.
**Rationale**: Google issues one grant per OAuth client per user: incremental auth (`include_granted_scopes`) adds scopes
to the same grant, and revoking any token revokes the whole grant. A per-tool token therefore cannot exist, so the tool
list, not the token, is what Sora switches on and off. Revoking only when nothing is left keeps installing a second tool
from breaking the first (edge case in spec.md) while still honouring "take access back".
**Consequences**: FR-017 is corrected to "withdraws Sorarin's access at Google when no installed tool still needs it".
Uninstalling a single tool stops Sora from using it immediately (the tool is absent from `GET /integrations`).

## D2. Scopes

**Decision**: `calendar` → `calendar.events`; `sheets`, `docs`, `drive` → `https://www.googleapis.com/auth/drive.file`;
`gmail` → `https://www.googleapis.com/auth/gmail.send`.
**Rationale**: Sheets and Docs APIs work on files created by the app with `drive.file` alone, so the sensitive
`spreadsheets` and `documents` scopes are avoided. `gmail.send` cannot read mail. `drive.file` cannot see files Sora
did not create; `calendar.events` covers events only. Owner decisions, and the smallest set that satisfies FR-012…016.

## D3. Back-compat with accounts connected before this feature

**Decision**: read-time fallback, no migration: a stored `GoogleToken` row (the pre-feature Calendar grant) is read as
an installed, healthy `calendar` with scope `calendar.events`. Any new install upgrades the record to the grant shape in
D1.
**Rationale**: one code path for old rows (no data migration to run or roll back), old events keep syncing (FR-019), and
the parallel server worker does not need a migration in the same change. A migration would buy nothing here because the
row's secret material is the same refresh token.

## D4. How core knows what is installed

**Decision**: `Agent` holds `installed: Option<Vec<String>>`; on the first turn of a session (and after any tool answer
reports 409) it fetches `GET /integrations` with the session token and keeps the installed ids. `tools::specs` receives
that list and only offers the tools of installed ids. Devices with their own provider keys (not signed in) get an empty
list once and never call the server.
**Rationale**: the model must not see an ability the account has not installed (FR-011); one GET per session keeps the
cost invisible, and clearing on 409 (uninstalled/reconnect elsewhere, e.g. on another device) refetches on the next turn.
**Alternatives**: a Host trait method (every host would have to fetch), a config field (runtime state in a parse-only
type), per-tool-call GET (a request on every turn).

## D5. Gmail: draft, then confirm

> Superseded by specs/012-integration-chat-states (research.md R4): every send now goes through a plan card the owner
> confirms; `gmail_draft` and the draft id are gone.

**Decision**: `gmail_draft` sends nothing; it returns the recipient, subject and body plus a draft id that is a hash of
those fields keyed by a per-process secret. `gmail_send` accepts only that exact draft id together with
`confirmed: true` and the same fields; the model sets `confirmed` only after the user said yes in that conversation.
**Rationale**: the send call cannot be reached without a draft made in this app process, matching FR-016's "read back,
then send only after the owner's explicit confirmation" without new state on the server.
**Alternative**: keeping drafts in `Agent` (plumbing the agent through `tools::run`, every call site and test) — more
code for the same guarantee.

## D6. Calendar writes and sync stay server-side

**Decision**: the `kalender` tool keeps talking to `/agenda`; the server decides whether a Google write happens
(`calendar` installed and healthy) and queues failed pushes for later. Push/pull rules (newest change wins, a local
delete is not resurrected) live in the server's agenda sync. The app's "Samakan sekarang" calls the existing
`POST /agenda/sync`, which now reports `{"sent": n, "received": m}`.
**Rationale**: FR-007/010/018 are data rules over the sealed grant and the mirrored rows; devices hold neither. It also
keeps offline behaviour unchanged (an event is saved locally first).

## D7. Transport and localization in the app

**Decision**: one `IntegrationsRepository` over the existing `ApiClient` (session token, cache for the GET); texts from
gen-l10n keys prefixed `integrations` in all four ARB files; errors through `userError(context.l10n, r)`; adaptive
sheet for the sync offer; `Readable` for the wide layout; install asks
`GoogleAuth.serverAuthCode([scope])` for exactly that tool's scope.
**Rationale**: FR-003 (one scope per install), FR-021 (plain words, no codes), the localization rules, and the house
responsive rules without new widgets.
**Alternative**: reusing `CalendarRepository.connect` for Calendar (it installs blindly and syncs at once, which would
skip the sync offer) — rejected; the repository keeps only its pre-existing `connected/sync/remind` duties.

## D8. Install states on a computer

**Decision**: the list and detail pages read the same server state everywhere; on a computer the install/reconnect
button is replaced by a plain "Pasang dari aplikasi HP" line, and the sync-offer sheet is not shown.
**Rationale**: FR-004; `GoogleAuth.serverAuthCode` needs the Android Google Sign-In plugin, and the browser flow exists
only for signing in.

## D9. Health

**Decision**: the server marks the grant broken when a refresh fails with `invalid_grant`; every installed tool then
reports `"health":"reconnect"` and calls answer 409 `integration_needs_reconnect`. A new install or reconnect
(any tool's code) restores health. The app only displays the state; it never probes Google.
**Rationale**: FR-018 wants the state on every device; a single grant means one broken refresh affects them all, so one
flag on the grant is the truthful model.
