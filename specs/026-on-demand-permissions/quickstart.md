# Quickstart: validate Short Onboarding, Permissions When Needed

Prerequisites: phone on adb, one `flutter run -d <phone>` attached (root `AGENTS.md` build rules), a brand-new user
state per `docs/reset-state.md` (back up first).

1. **Two-screen onboarding (US1)**: sign in as new → welcome → done → chat. Type "halo" → a reply arrives with no
   permission granted (`adb shell dumpsys package org.atomiklabs.sora | rg RECORD_AUDIO` shows not granted).
2. **Mic on voice (US2/US3)**: tap voice mode → explanation page (orb in mic shape, clip plays) → Not now → chat
   stays text, snackbar says why. Tap again → Allow → system dialog → allow → voice offer (US4) → Later → listening.
3. **Tool permission (US2)**: ask "telepon <kontak>" → page names Telepon + Kontak → Allow both → call starts.
   Repeat on a fresh state with Not now → Sora's reply says it needs that permission and where to allow it.
4. **Permanent refusal (US3)**: refuse a dialog twice → next time the page offers Open settings.
5. **Existing user**: install over a build where onboarding was done → no onboarding.
6. **Assistant (US5)**: Settings → default assistant row opens the system setting.

Automated: `flutter test test/features/onboarding test/features/assistant test/features/chat/chat_view_test.dart`
(steps list, gate decisions, tool refusal text, voice offer once).
