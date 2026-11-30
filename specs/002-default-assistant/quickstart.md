# Quickstart: validate the default assistant overlay

Prerequisites: debug build on the phone (USB), signed in, Sora set as default assistant (story 2).

1. **Setup (US2, SC-003)**: Settings → "Jadikan Sora asisten default" → pick Sora → back; the row says Sora is the
   assistant. Time it.
2. **Ini apa (US1, SC-001/002)**: open a picture in Gallery, hold power (or corner swipe), say "ini apa?". The card
   appears < 1 s (log `assist start` timestamps), the reply names the subject. Follow-up "jenisnya apa?" without wake
   word. Close: mic released (log `assist stop`, hub `HP diam` or idle).
3. **Protected screen (FR-009)**: open a banking app, gesture, "ini apa?" → Sora says it can't see this screen.
4. **Act (US3, SC-004)**: e-wallet receipt → "catat ini" → record in Keuangan with amount and merchant.
5. **Page (US4)**: browser article → "ringkas artikel ini" → log shows `baca_halaman` with the article link.
6. **Glasses linked (FR-012)**: glasses connected → gesture → phone listens during the card.
7. **No capture outside (SC-005)**: logcat over normal use shows no `assist start` without a gesture.
