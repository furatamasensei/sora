# Feature Specification: Memory

**Feature Branch**: `feat/memory-instructions`
**Created**: 2026-12-03
**Status**: Implemented
**Input**: Sora stores facts about the owner separately from sessions; they survive session deletion and are used in every new conversation on every device. Owner decisions: Sora saves the facts worth remembering automatically, through a new core tool (`ingat`: add / update / forget), and says so briefly in its reply ("aku ingat ya"). Facts are injected into the system prompt of each new talk, capped (newest 100 facts / ~2000 characters). Settings gets a "Memori" section: a switch "Sora boleh mengingat" (default on; off means the tool is not offered and stored facts are not injected) and a page listing every fact, newest first, with delete per fact and "Hapus semua" with confirmation. Storage: a per-account server store `/memories` sealed like `/memos` (GET returns the map, PUT upserts, null deletes), with migration, model, action, route and tests.

## Clarifications

### Session 2026-12-03

- Q: Where does the "Sora boleh mengingat" switch live? A: In the account's `/settings` document under `remember` (default `true`), read by every device through `/prefs` together with the custom instructions; written from the Settings page.
- Q: What do the fact ids look like, and how does Sora update or forget one? A: `f<unix-seconds>_<hash>`; the prompt lists each fact with its id, so the model can pass it to `update`/`forget`.
- Q: What happens when remembering is turned off? A: The `ingat` tool is not offered and stored facts are not injected, but the facts stay on the account until the owner deletes them.
- Q: Are facts deleted from the account when the session they came from is deleted? A: No; facts are separate and outlive the talk.
- Q: What is a fact's maximum length? A: 300 characters; a longer one is refused and Sora is told to shorten it.
- Q: How are the facts capped in the prompt? A: Newest first, at most 100 facts and 2000 characters of them.
- Q: May the glasses save and read facts? A: Yes: `/memories` and `/prefs` accept a device token (`caller::current`), unlike `/settings` which is phone/desktop only.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sora remembers what matters (Priority: P1)

The owner says "namaku Donny, tapi panggil Don" or "aku nggak suka pedas". Sora saves that as a fact without being asked and answers normally, adding a short "aku ingat ya". In a later conversation, also from another device, Sora already knows it and uses it without the owner repeating it.

**Why this priority**: This is the feature's whole point: continuity across talks and devices.

**Independent Test**: Say a name in one talk, start a new talk (or delete the old one), ask "siapa namaku?"; Sora answers with the name.

**Acceptance Scenarios**:

1. **Given** the owner mentions their name, **When** Sora answers, **Then** a fact is saved on the account and the reply says briefly that it is remembered.
2. **Given** a fact exists, **When** a new talk starts on any device, **Then** the fact is in the system prompt without the owner asking.
3. **Given** the owner corrects a fact ("bukan Don, Donny"), **When** Sora saves the correction, **Then** the old fact is updated rather than duplicated.
4. **Given** the talk that produced a fact is deleted, **When** a new talk starts, **Then** the fact is still used.

---

### User Story 2 - The owner controls what is remembered (Priority: P1)

In Settings → Memori the owner sees the "Sora boleh mengingat" switch (on by default) and a page with every fact, newest first. One fact can be swiped away or deleted with its icon; "Hapus semua" asks first. Turning the switch off stops new facts and hides the old ones from Sora; turning it back on restores them.

**Why this priority**: Memory is personal data; control is not optional.

**Independent Test**: Turn the switch off, start a talk, mention a name: no `ingat` call and the name is not in the prompt. Turn it on again: the old facts return.

**Acceptance Scenarios**:

1. **Given** the switch is off, **When** a talk starts, **Then** the `ingat` tool is not offered and facts are not injected; the custom instructions still apply.
2. **Given** a fact in the list, **When** the owner deletes it, **Then** it is removed from the account and from the next talk.
3. **Given** facts exist, **When** the owner taps "Hapus semua" and confirms, **Then** every fact is deleted; cancelling changes nothing.
4. **Given** the owner deletes a fact on one device, **When** another device opens the page, **Then** it is gone there too.

---

### User Story 3 - Never a secret (Priority: P1)

Sora never stores passwords, PINs, card numbers, or the `⟦rahasia-N⟧` placeholders the secrets vault puts in notes. The prompt says so, and the tool refuses a placeholder even if the model tries.

**Why this priority**: A memory store that can hold credentials turns a convenience into a breach.

**Independent Test**: Ask Sora to remember a password: no fact holds it; if a placeholder reaches the tool, it answers with an error.

**Acceptance Scenarios**:

1. **Given** a secret in the talk, **When** Sora considers remembering, **Then** the secret is not saved as a fact.
2. **Given** a fact text containing `⟦rahasia`, **When** `ingat` runs, **Then** it refuses and stores nothing.

### Edge Cases

- Offline or own API keys: `context()` returns nothing; the prompt has no memory and no `ingat` tool; the talk still works.
- A fact updated on another device during a talk: the next turn reads `/prefs` again, so the change applies to the next message.
- A fact list longer than the cap: the oldest facts fall off the prompt, but stay on the account and in the app list.
- The server refuses a save: the page rolls the deletion back and says plainly it could not save.
- Signing out: the in-memory snapshot is dropped so the next account never sees it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Sora MUST save a fact automatically when the owner says something worth keeping in another talk, through the `ingat` tool (`add`, `update`, `forget`), without asking first.
- **FR-002**: The reply that saves a fact MUST say briefly that it is remembered.
- **FR-003**: Facts MUST be stored per account on the Sorarin server in `/memories` (sealed), separate from `/sessions`, and MUST survive deletion of the talk.
- **FR-004**: Every new talk MUST receive the account's facts in its system prompt, newest first, at most 100 facts and 2000 characters.
- **FR-005**: The prompt MUST list each fact with its id so the model can update or forget exactly one.
- **FR-006**: Credentials and `⟦rahasia-N⟧` placeholders MUST NOT be stored; the tool MUST refuse them.
- **FR-007**: The "Sora boleh mengingat" switch MUST default to on, live in `/settings` (`remember`), and be applied on every device; off MUST remove the tool and the injected facts.
- **FR-008**: Settings MUST show the switch and a page listing every fact, newest first, with per-fact delete (swipe or icon) and "Hapus semua" with confirmation.
- **FR-009**: A deletion MUST be optimistic and MUST roll back with a plain message when the server refuses.
- **FR-010**: Data MUST be prefetched at sign-in and pages MUST open from the repository snapshot, without a loading spinner.
- **FR-011**: `/memories` MUST accept the phone's session token and the glasses' device token; every device MUST see the same facts.
- **FR-012**: All user-facing text MUST exist in the four app languages (en, id, ja, pt).

### Key Entities

- **Fact**: `{id, text, created}`; id `[A-Za-z0-9_-]{1,64}`, text 1..300 characters, `created` Unix seconds. Kept per account in the `memories` table.
- **MemoryPrefs**: the switch (`remember`) plus the custom instructions, read through `/prefs`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A fact said in one talk is used in the next talk on another device without being repeated.
- **SC-002**: Deleting the talk does not delete the fact.
- **SC-003**: With the switch off, no `ingat` call happens and no fact text appears in the prompt.
- **SC-004**: A secret or placeholder never reaches the stored map.
- **SC-005**: The memory page opens with the prefetched list; no spinner when the account answered at sign-in.