# Research: Custom Instructions

1. **Store in `/settings`, not a new table.** The two strings are account preferences exactly like `speak` and
   `voiceprint`; the existing merge keeps last-writer-wins per key and needs no migration. Rejected: another sealed
   document and another handler for two strings.

2. **Read through `/prefs`.** `/settings` refuses the glasses' device token. `/prefs` (introduced for memory) returns
   `about` and `style` with the switch and facts, so one GET per turn gives `core` everything. Rejected: widening
   `/settings` to device tokens (it also exposes the voiceprint document).

3. **Prompt section, not a tool.** Instructions are part of the fixed system prompt, before the turn's situation line,
   so the provider cache still works and every reply sees them. An empty value contributes no line.

4. **Per-turn read, previous value on failure.** `context()` replaces the stored context only when `/prefs` answers, so
   an offline turn keeps what it knew instead of forgetting the instructions.

5. **Debounced auto-save.** A field saves 600 ms after the last keystroke and on page close; there is no Save button, so
   the owner cannot lose an edit by navigating away. Rejected: explicit save (extra tap, stale text if forgotten).

6. **1500 characters in the app.** `TextField.maxLength` stops input and shows the counter. The server stores whatever
   `/settings` receives, like the other settings values; the limit exists to keep the prompt bounded.