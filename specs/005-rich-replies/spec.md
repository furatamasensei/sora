# Feature Specification: Rich replies (generative UI, OpenUI Lang)

**Branch**: `005-rich-replies` | **Created**: 2026-11-30 | **Status**: Approved in chat (sub-project 3 of 3)

## User Scenarios

### US1 - A reply that shows, not only tells (P1)

The user asks "pengeluaranku bulan ini gimana?". Sora answers in a sentence, and under it the chat shows a card with
the total, a progress bar per budget and a bar chart per category. In voice mode only the sentence is spoken.

**Acceptance**: the text shows first; the UI under it builds up while streaming without broken pieces; nothing of the
UI markup is spoken; a reopened conversation shows the same UI.

### US2 - Tap instead of type (P1)

Sora offers choices ("Mau dicatat sebagai Makan atau Belanja?") as buttons or chips; tapping one sends that answer to
Sora. A small form (e.g. a budget amount) sends its values when submitted. Links open in the browser.

## Requirements

- **FR-001**: Replies may end with one fenced ```` ```openui ```` block written in OpenUI Lang (`name = Component(args)`,
  `root` entry, forward references, `$variables`, `@Action(...)`).
- **FR-002**: Components: Stack, Row, Card, Text, List, ListItem, Table, Stat, Progress, BarChart, LineChart, PieChart,
  Button, Buttons, Chips, Form, Input, Select.
- **FR-003**: Actions: `@ToAssistant(message)` sends the message (with `$variable` values filled in), `@OpenUrl(url)`,
  `@Set($var, value)`.
- **FR-004**: While streaming, unfinished statements and unknown components are hidden, never shown as errors.
- **FR-005**: The block is never spoken; the text is.
- **FR-006**: Only the app's chat (phone and desktop) gets the components in Sora's prompt; the assistant card and the
  glasses do not.
- **FR-007**: Stored conversations keep the block, so reopening shows the UI again.

## Success Criteria

- **SC-001**: A finance summary question answers with a card + chart rendered correctly on the phone.
- **SC-002**: 0 characters of UI markup spoken or shown as raw text in a finished reply.
