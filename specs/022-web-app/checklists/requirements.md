# Requirements checklist: Sora on the web

- [x] No user-facing string was added (the web reuses the app's texts and the server's own codes).
- [x] The provider key stays on the server; the page holds only the session token.
- [x] The web build reaches no `dart:io`, rinf or native plugin.
- [x] The automation's behaviour is unchanged (same limits, prompt, tools, metering).
- [x] Refusals are the app's existing codes, before any provider call.
- [x] A failed turn still ends the reply bubble (`failed`), never leaves the page writing.
- [x] The chat page's voice mode and attachments are hidden, not broken.
- [ ] Live token streaming (see research R3).
- [ ] Stored conversations and their archive on the web.