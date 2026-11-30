# Quickstart: verify the chat home

Prerequisites: local server running with `server/.env` (see `docs/google-cloud-setup.md`), the phone on USB with
`adb reverse tcp:8080 tcp:8080`, the app built per AGENTS.md (cargokit patch, arm64 only) with
`--dart-define=SORARIN_SERVER=http://127.0.0.1:8080`, signed in.

1. **Empty chat, mic off**: start the app → empty chat, small orb, composer. Check the mic is closed:
   `adb logcat | rg "HP mendengarkan"` shows nothing after start; saying "hai Sora" does nothing.
2. **Streaming**: send "jelaskan singkat cara kerja pelangi" → your bubble at once; the reply grows in several
   visible steps (timeline: more than one `part` event in the hub log); no TTS line in the log.
3. **Tool activity**: send "kurs dolar hari ini?" → the reply shows "Mencari di web…" before text.
4. **Stop**: send a long request, tap stop while it streams → text stops, marked stopped; send works again.
5. **Voice mode**: tap the mic → orb grows, "HP mendengarkan" in the log, no wake word needed; ask "yang tadi dalam
   rupiah berapa?" → spoken answer using the typed question; say "makasih" → back to text mode, mic closed, all
   messages in one conversation.
6. **Actions**: copy a reply and paste it; thumbs down → server: `select rating, question from feedback` shows it,
   with no email and `[rahasia]` for kept secrets; read aloud speaks it in text mode, tapping again stops.
7. **Conversations**: restart the app → empty chat; the drawer lists the previous conversation first; open it and
   ask a follow-up that depends on it → correct answer, it stays first.
8. **Card isolation**: during an app conversation use the power-key card, close it, return → the app chat is
   unchanged and continues; the card's talk is its own drawer entry.
9. **Desktop**: run the desktop app, open the phone's conversation from the drawer, continue it; back on the
   phone, reopen it → the desktop turns are there.
