# Feature Specification: Composer Stacked Cards and Form Restyle

**Feature Branch**: `027-composer-cards-forms`
**Created**: 2026-12-04
**Status**: Draft
**Input**: The composer stops rendering slash suggestions, the picked command and the attachment preview inside its
pill; they sit in a narrower card stacked above it. Every form in the app is restyled to the app's own look (the
composer's): filled surface, large rounded corners, no outline or underline, labels above fields, no Material
floating label. The owner: "I really don't like how the default Material form widgets look."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Slash commands in a stacked card (Priority: P1)

The owner types "/" in the chat composer. Instead of the list growing the composer itself, a card appears above the
composer, slightly narrower than it and tucked behind its top edge, listing the matching commands. Picking one closes
the list; the picked command shows in the same stacked card, above the text field, with a way to remove it.

**Why this priority**: the request's first ask; the composer currently jumps in size and the list squeezes the
typing area.

**Independent Test**: type "/", "/ca", pick "/catat", remove it; the composer pill keeps its height throughout.

**Acceptance Scenarios**:

1. **Given** an empty composer, **When** the owner types "/", **Then** a card listing commands appears above the
   composer, narrower than it on both sides, and the composer pill does not change height.
2. **Given** the command card is open, **When** the owner types more letters, **Then** the list narrows to matches;
   with no match the card closes.
3. **Given** a command is picked, **When** the owner looks above the field, **Then** the picked command shows in the
   stacked card with a remove control, and typing continues in the unchanged pill.
4. **Given** voice mode starts, **When** a card is showing, **Then** the card hides.

### User Story 2 - Attachments in the same stacked card (Priority: P1)

The owner attaches a photo or file. Its preview shows in the stacked card above the composer (with remove), not
inside the pill. A picked command and an attachment can show together in that one card.

**Independent Test**: attach an image, then a file, with and without a picked command; remove each.

**Acceptance Scenarios**:

1. **Given** an image is attached, **Then** its thumbnail with a remove control shows in the stacked card.
2. **Given** a file and a command are both picked, **Then** both show in the card, the command first.
3. **Given** the message is sent, **Then** the card closes.

### User Story 3 - Forms that look like Sora (Priority: P1)

Every form in the app (to-do, notes, finance, agenda, debts, budget, settings, instructions, BYOK, automations,
login-adjacent pages) uses one look: fields filled with the composer's surface colour, large rounded corners, no
outline or underline in any state, the field's label as small text above it, a visible but quiet focus state.
Dropdowns, segmented choices, switches, checkboxes and date/time pickers follow the same look.

**Independent Test**: open each form; no field shows a Material outline, underline or floating label; labels sit
above fields; the focused field is distinguishable.

**Acceptance Scenarios**:

1. **Given** any text field with a label, **Then** the label is shown above the field and stays when text is typed.
2. **Given** a field gets focus, **Then** it shows a quiet focus ring without a Material underline animation.
3. **Given** a field has an error, **Then** the error text shows below it and the field is marked in the error colour.
4. **Given** a segmented choice, switch, checkbox, dropdown or date/time picker, **Then** it uses the app's rounded,
   filled look in light and dark themes.
5. **Given** the chat composer, **Then** it looks exactly as before.

### User Story 4 - Save always reachable in long sheets (Priority: P2)

In a long form sheet (finance "Add by hand"), the Save button stays reachable: the sheet scrolls and the action sits
at its bottom above the keyboard. QA found Save off-screen.

**Acceptance Scenarios**:

1. **Given** the finance manual entry sheet on a phone with the keyboard open, **Then** Save is visible without
   scrolling past the screen edge.

### Edge Cases

- Large text (200%): stacked card and labels wrap without overflow; the card scrolls when long.
- Wide window: the card keeps the composer's maximum width minus its inset.
- Web (no attachments): only the command card applies.
- Dark and light themes: the card is one tone apart from the composer so the stack reads.
- Fields with only a hint (no label) keep the hint inside the field.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The composer pill MUST NOT change height when commands are suggested, a command is picked or a file is
  attached.
- **FR-002**: Command suggestions, the picked command and the attachment preview MUST show in one card stacked above
  the composer, inset from both its sides and visually tucked behind its top edge.
- **FR-003**: The stacked card MUST animate in and out and hide in voice mode.
- **FR-004**: Every text field outside the composer MUST be filled with the composer's surface colour, have large
  rounded corners, and show no outline or underline at rest.
- **FR-005**: A labelled field MUST show its label above the field, never as a floating label inside it.
- **FR-006**: Focus and error states MUST be visible (focus ring, error colour and message) without Material
  underline/outline styling.
- **FR-007**: Segmented choices, switches, checkboxes, dropdowns and date/time pickers MUST follow the same look from
  one shared place, not per screen.
- **FR-008**: The composer's own look MUST stay unchanged.
- **FR-009**: Long form sheets MUST keep their primary action reachable with the keyboard open.

### Key Entities

- **Stacked card**: the tray above the composer; holds suggestions, or the picked command and attachment.
- **Form look**: one shared definition of field, label, focus, error and control styling.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 0 screens show a Material underline, outline or floating label on a form field (checked on every form).
- **SC-002**: Composer height is identical (±0 px) with and without suggestions, picked command or attachment.
- **SC-003**: Every form control type listed in FR-007 is styled from one shared place.
- **SC-004**: Finance manual entry can be saved on a 1220×2712 phone with the keyboard open in one try.

## Assumptions

- "Our design" = the composer: surface container colour, ~20–28 px radius, no border; the owner was away when this
  was written, so these values are chosen by us and can be tuned.
- Labels above fields (not placeholder-only) keep forms readable and accessible.
- Chips and dialogs keep their current theme; only form controls change.
- "The rest" in "find a similar pattern for the rest" = the other things inside the composer (picked command,
  attachment).
