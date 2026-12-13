# Feature Specification: English-only model surface

**Feature Branch**: `feat/043-english-model-surface`

**Created**: 2026-12-13

**Status**: Draft

**Input**: User description: "Rewrite every prompt, tool name, tool description, parameter description and tool result text that the chat model reads into English, across the Sorarin server and the Sora app's device tools, so Sora stops answering in the wrong language. Sora still replies in the language of the owner's latest message (Japanese incl. romaji, Indonesian, English, Portuguese), falling back to the app language. User-visible app strings stay localized."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sora answers in the language the owner spoke (Priority: P1)

The owner talks to Sora in Japanese (kanji, kana or romaji), Indonesian, English or Portuguese. Sora answers in that same language, whatever language the app is set to, and does not add a translation in another language.

**Why this priority**: Today Japanese speech is answered in English (seen on 2026-12-13, "そら日本語は難しいです" → English reply). The owner traced it to instructions written in a mix of Indonesian and English; the model follows the instruction language instead of the owner's.

**Independent Test**: Send one message in each of the four languages (plus one romaji line) to the chat with the app set to English, and once with it set to Indonesian; every reply is in the message's language.

**Acceptance Scenarios**:

1. **Given** the app is set to English, **When** the owner says "そら日本語は難しいです", **Then** Sora replies in Japanese only.
2. **Given** the app is set to Indonesian, **When** the owner types "nihongo wa muzukashii desu ne", **Then** Sora replies in Japanese.
3. **Given** any app language, **When** the owner writes in Portuguese, **Then** Sora replies in Portuguese.
4. **Given** a message whose language cannot be told (a name or a number), **When** Sora answers, **Then** it answers in the app's language.

---

### User Story 2 - Titles and memories follow the talk's language (Priority: P2)

A new talk gets its title, and what Sora remembers about the owner is written, in the language the owner used in that talk.

**Why this priority**: The owner saw an English title and Indonesian memories for a Japanese talk.

**Independent Test**: Start a talk in Japanese that mentions a lasting fact ("I like matcha" in Japanese); the title and the stored memory are in Japanese.

**Acceptance Scenarios**:

1. **Given** a first message in Japanese, **When** the talk is titled, **Then** the title is in Japanese.
2. **Given** the owner states a lasting fact in Japanese, **When** Sora remembers it, **Then** the memory is written in Japanese.

---

### User Story 3 - Every tool keeps working after the rename (Priority: P1)

Every tool Sora uses (lists, calendar, notes, finance, debts, places, web search, maths, memory, attachments, plans, Google, plugins, and the phone's and laptop's own tools: messages, calls, music, navigation, alarms, camera, location, browser) works exactly as before under its new English name and English description.

**Why this priority**: The rename touches the contract between server and apps; a broken tool is worse than a wrong language.

**Independent Test**: The existing tool tests pass under the new names, and a phone turn that uses a device tool (e.g. setting an alarm) completes.

**Acceptance Scenarios**:

1. **Given** the renamed server, **When** the owner asks to add a to-do, **Then** the to-do is added and Sora confirms it.
2. **Given** the renamed app on the phone, **When** the owner asks to navigate somewhere, **Then** the phone's navigation opens.
3. **Given** an older app that still sends its device tools under Indonesian names, **When** the owner uses one, **Then** it still works.

### Edge Cases

- A tool returns an error: Sora tells the owner plainly in the owner's language, never the English error text itself.
- The owner mixes languages in one message ("oh wait, actually gw punya edge cases baru ... you are smart enough to reply in indonesian."): Sora answers in the message's main language, the one most of its sentences are written in; words, terms and short phrases from another language inside it (like "edge cases", "like this", a closing English line) do not decide it. When no language clearly dominates, Sora keeps the language of the talk so far, then the app's language.
- Speech-to-text labels the language wrongly (English speech labelled Indonesian): the reply follows the words, not the label.
- Data the owner wrote (notes, to-dos, memories, place names) stays in the language it was written in; only the model's instructions change.
- Saved talks and automations made before the change keep working.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every instruction the chat model reads (system prompts for phone, desktop and web, chat formatting rules, the time/location line, the owner context, integration and plugin lines, the summary heading, the title, memory and summary helpers) MUST be written in English only.
- **FR-002**: Every tool name, tool description and parameter description the model sees, on the server and in the apps' device tools, MUST be English.
- **FR-003**: Every fixed text a tool returns to the model (results, confirmations, errors) MUST be English; data the owner wrote MUST be returned unchanged.
- **FR-004**: Sora MUST reply in the main language of the owner's latest message (the language most of it is written in), recognising Japanese in kanji, hiragana, katakana or romaji, and Indonesian, English and Portuguese by their words; a mixed message follows its main language, not its last words; when no language dominates it MUST keep the talk's language so far, and only when that cannot be told either, the app's language.
- **FR-005**: Sora MUST NOT add a translation in another language to a reply unless the owner asks for one.
- **FR-006**: A talk's title and the memories saved from it MUST be in the language the owner used in that talk.
- **FR-007**: The server MUST accept device tools sent by an older app under their Indonesian names, so an older app keeps working.
- **FR-008**: Every text a user reads in the app (buttons, labels, activity lines, errors shown) MUST stay localized as today; renaming a tool MUST NOT change what the owner sees.
- **FR-009**: Fixed lines the server writes itself for the owner to read or hear MUST be in the same language as Sora's reply in that talk, i.e. the talk's main language as decided by FR-004, in all four languages (Indonesian, English, Japanese, Portuguese); only when that language cannot be told MUST they use the app's language, and they MUST NOT fall back to English for a Japanese or Portuguese owner. This covers plan card prompts ("check it, then confirm or cancel"), plan results ("plan done", "step 2 failed", "plan cancelled") and the lines a scheduled automation posts when it cannot run ("subscription not active", "monthly quota used up", "ran out of time"), which follow the owner's app language because no talk precedes them.
- **FR-010**: Behaviour other than language MUST NOT change: which tool is chosen for a request, confirmations, privacy rules and secret handling stay as they are.

### Key Entities

- **Model instructions**: the system messages assembled for each chat turn, plus the helper prompts (title, memory, summary).
- **Tool**: a capability with a name, a description, parameters and result texts; lives on the server or on a device (phone, laptop, browser).
- **Device tool list**: the tools an app announces with each turn; old apps announce Indonesian names.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In a probe of 20 owner messages (5 each in Japanese incl. romaji, Indonesian, English, Portuguese) run with the app set to English and again set to Indonesian, 100% of replies are in the message's language.
- **SC-002**: A scan of every model-facing text finds no Indonesian instruction words left.
- **SC-003**: Every tool test that passed before the change passes after it under the new names.
- **SC-004**: A device tool turn (alarm, navigation) completes on the phone with the new app, and with an older app build.
- **SC-005**: No user-visible string in the app changes language.
- **SC-007**: 5 mixed messages that are mostly Indonesian with English terms and an English closing line are all answered in Indonesian; 5 mostly English messages with Indonesian words are all answered in English.
- **SC-006**: A plan confirmed, cancelled and failed in a Japanese talk, and again in a Portuguese talk, shows and speaks every fixed line in that talk's language.

## Assumptions

- Voice mode's separate Gemini Live prompt and tool list are out of scope: spec 044 removes them, and web voice moves to the shared voice loop that uses the prompts rewritten here.

- The server and the app are released together; older apps in the field send Indonesian device tool names until updated (covered by FR-007).
- Tool names are lower snake case English (e.g. `lists`, `calendar`, `set_alarm`); the exact names are a planning decision.
- Japanese, Indonesian, English and Portuguese are the supported reply languages (the app's four languages); other languages fall back to the app's language.
- No deploy to the live server is part of this work; verification runs locally and through probes.
- Constitution V (4.0.0, plain words in the user's language) covers what users read and hear; model-facing text is English by that same principle.
