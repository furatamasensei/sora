# Research: Session archive and delete

## Decision: store the flag inside the existing session object

**Rationale**: the server already merges a per-account map and core reads every object; a new endpoint or table
would duplicate the store.

**Alternatives considered**: a separate `/sessions/archived` list (two sources of truth), a device-local filter
(does not follow the account).

## Decision: core save is a read-modify-write

**Rationale**: PUT replaces the whole object; reading the map first (already done on the first save for pruning)
lets `save()` copy `archived` onto the new object. The cost is one GET per save, which the first save already
pays.

**Alternatives considered**: a server-side merge that preserves unknown fields (changes PUT semantics for every
caller).

## Decision: server validates the optional field

**Rationale**: `session_ok` counts exact keys; without the change every save of an archived talk, and every app
archive, returns 400.

**Alternatives considered**: relax validation to allow unknown keys (loses the typo guard).

## Decision: pruning by last activity only

**Rationale**: archived sessions are not favorites; they should age like the rest, and `stale()` already sorts by
`updated`. A test pins that archived sessions are not dropped sooner than an equally old active one.

## Decision: app actions read-modify-write the raw map

**Rationale**: the app needs the whole object to PUT it back; the repository keeps the raw GET body in memory so
Archive/Delete do not fetch twice.

## Decision: red confirmation

**Rationale**: the brief asks for a destructive red button; extend the shared `confirm` with an optional
`destructive` style instead of duplicating a dialog.
