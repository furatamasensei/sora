# Feature Specification: Location on demand, no hardcoded town

**Feature Branch**: `001-location-on-demand`
**Created**: 2026-11-30
**Status**: Draft
**Input**: Approved design `docs/superpowers/specs/2026-11-30-location-on-demand-design.md`

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Places near where I am (Priority: P1)

A user anywhere in Indonesia asks Sora on the phone "cari kafe terdekat". Sora finds cafés around the user's
current position, not around a fixed town.

**Why this priority**: Today every user gets results from Sukamaju; place search is wrong for anyone else.

**Independent Test**: With location permission granted, ask for a nearby place type from a position outside
Sukamaju; every result lies within a few kilometres of that position.

**Acceptance Scenarios**:

1. **Given** location permission is granted and no recent position is known, **When** the user asks for a nearby
   place, **Then** the phone takes one position fix and the results are around it.
2. **Given** a position was taken a few minutes ago, **When** the user asks for another nearby place, **Then** that
   position is reused without a new fix.

---

### User Story 2 - No location icon all day (Priority: P1)

With Sora running in the background (glasses connected or not), the phone's location indicator is off except for
the moments a position is actually being taken.

**Why this priority**: A location icon that never goes away looks creepy and drains battery.

**Independent Test**: Run Sora for 30 minutes with glasses connected and no place requests; the location indicator
never appears. Make one place request; the indicator appears only briefly.

**Acceptance Scenarios**:

1. **Given** Sora is running and nothing needs a position, **When** time passes, **Then** no position is requested.
2. **Given** an ordinary question (the time, a note, a to-do), **When** Sora answers, **Then** no
   new position is requested.

---

### User Story 3 - The glasses still know where I am (Priority: P2)

The glasses, connected to the phone, answer "masjid terdekat" with places around the user.

**Why this priority**: The glasses lose their continuous position feed; they must still work for nearby searches.

**Independent Test**: With the glasses connected and no recent position, ask the glasses for a nearby place; the
glasses obtain a position from the phone and answer with nearby results.

**Acceptance Scenarios**:

1. **Given** the glasses have no recent position, **When** a nearby search runs on the glasses, **Then** they ask
   the phone, which takes one fix and replies, and the results are around it.
2. **Given** the phone does not answer within a few seconds, **When** the search runs, **Then** the glasses search
   without a position and Sora asks the user for the area if the query names none.

---

### User Story 4 - Sora names the right town (Priority: P3)

When Sora mentions where the user is (time/place questions, speech recognition hints), it uses the town of the
user's actual position, or says it does not know.

**Independent Test**: From a position in another town, ask "aku lagi di mana?"; Sora names that town or says it does
not know, never Sukamaju.

### Edge Cases

- Location permission denied or turned off: no fix is attempted; place searches without a named area make Sora ask
  for the area; nothing breaks.
- No GPS signal (indoors): the fix times out within a few seconds; the last known position is used if recent,
  otherwise Sora asks for the area.
- The user moves far after a fix: a fix older than the cache age is not reused for nearby searches.
- Reverse geocoding unavailable (offline): Sora uses coordinates internally and names no town.
- Laptop without GPS: an optional configured town may still be used there.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The phone MUST NOT request location continuously; a position fix is taken only when a feature needs it.
- **FR-002**: A position fix MUST be reused for ~10 minutes before a new fix is taken for a nearby search.
- **FR-003**: Ordinary conversation turns MUST use only an already-known position and never start a new fix.
- **FR-004**: Nearby place search MUST use the user's current position when available.
- **FR-005**: The glasses MUST be able to request a position from the connected phone on demand and receive it.
- **FR-006**: The phone build MUST NOT contain a hardcoded town; the town name MUST come from the user's position.
- **FR-007**: When the position is unknown, Sora MUST say so and ask for the area instead of assuming a town.
- **FR-008**: Place search MUST keep its current map data source.
- **FR-009**: A configured town MUST remain optional for devices without GPS (laptop).

### Key Entities

- **Position fix**: latitude, longitude, time taken; reused while recent.
- **Town name**: derived from a position fix; cached with it.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Over 30 minutes of idle Sora (glasses connected), the location indicator is shown 0 times.
- **SC-002**: A nearby search from a town other than Sukamaju returns results within 5 km of the user in 100% of
  tested cases with a position available.
- **SC-003**: The glasses answer a nearby search with a position-based result within 10 seconds of the question.
- **SC-004**: No user-facing answer names Sukamaju when the user is elsewhere.

## Assumptions

- "Recent" means about 10 minutes; a fix waits at most a few seconds.
- Location permission is "while in use"; Sora's existing foreground service allows a fix while the screen is off.
- The glasses firmware can be reflashed with the change.
