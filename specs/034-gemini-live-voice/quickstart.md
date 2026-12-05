# Quickstart: validate Gemini Live voice mode

Prereq: `GEMINI_API_KEY` in `sorarin/server/.env` from a project without billing; server running locally.

1. Token: `curl -X POST $SERVER/voice/live -H "Authorization: Bearer $SESSION" -d '{"tz":420}'` → 200 with `token`.
   Without the key → 503 `voice_unavailable`.
2. Tool: `curl -X POST $SERVER/voice/tool -H "Authorization: Bearer $SESSION" -d '{"name":"baca_todo","args":{},"tz":420}'`
   → 200 `result` text.
3. Web: `flutter run -d chrome`, tap the mic, allow it, say "halo Sora" → spoken reply, both lines in chat; ask
   "apa agendaku besok?" → answer from the agenda; say "tambahin todo beli susu" → todo appears.
4. Phone: attached `flutter run -d <phone>`, same three sentences in voice mode; interrupt Sora mid-sentence → she stops.
5. Desktop: `flutter run -d windows`, same.
6. Fallback: empty the key, restart the server → phone/desktop voice uses the old pipeline; web shows the message.
7. SC-003: read the 20-sentence list through both pipelines and count misheard sentences.
