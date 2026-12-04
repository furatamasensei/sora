# Research: Short Onboarding, Permissions When Needed

## R1. Where the explanation page comes from
- **Decision**: extract the onboarding's frame (VoiceGlow, VoiceRing with `shape`, sliding body, title/body/actions
  page) into `OnboardingFrame`; `PermissionPage` and `Onboarding` both build on it. Clips stay `_permClip`
  (`mic`, `location`, `notif`, `notif_read`, `contacts`, `phone`, `overlay`); a key without a clip (Kalender) shows text.
- **Rationale**: the user asked to reuse the onboarding; one frame keeps both identical (constitution II).
- **Alternatives**: a bottom sheet (rejected by the user's answer), copying the onboarding widget (duplication).

## R2. How a tool asks while Sora is answering
- **Decision**: `PhoneTool.permissions` lists capability keys; `PhoneTools.run` calls `gate(keys)` before `tool.run`.
  The gate (in the engine) returns false at once when the app is not resumed (assistant card, screen off) and
  otherwise pushes `/permission?keys=…` and awaits its result. Refused → the tool throws a plain reason naming the
  permission and Devices & permissions; the model words it in the reply (existing tool-error path).
- **Rationale**: one place for every tool. The brain waits for a tool result only 25 s
  (`app/native/hub/src/actors/phone/host.rs` `run_extra`), too short for reading the page, hearing the clip and
  answering the system dialog: the deadline rises to 90 s (a tool that never answers still ends).
- **Alternatives**: each tool requesting itself (eight copies, no explanation page).

## R3. Tool → permission map
| Tool | Keys |
|------|------|
| telepon | Telepon, Kontak |
| baca_pesan / balas_pesan | Baca notifikasi (pesan) |
| lokasi_sekarang | Lokasi |
| navigasi, putar_musik | Tampil di atas app lain (opens another app; needed only from the background) |
| alarm, kontrol musik | none |
- Overlay is asked only when the app is not in front at run time; in front the app opens the other app itself.

## R4. Permanently refused
- **Decision**: `permission_handler`'s `isPermanentlyDenied` after a refusal → the page switches to "Open settings"
  (`openAppSettings`), as the onboarding's required-permission path already does; on resume it re-checks.

## R5. Voice offer
- **Decision**: after the mic is granted in `_startVoice`, if `view.voice < 0` and pref `voice_offered` is unset, show
  a page in the same frame: "Record my voice" → `startEnroll()` (home's EnrollView takes over) / "Later"; both set
  `voice_offered`. Account voiceprint pulled at sign-in sets `voice >= 0`, so no offer.

## R6. Existing users and launch behavior
- **Decision**: `onboarded` stays the gate (existing users skip). Remove "login with missing permissions → onboarding"
  and the launch `askPermissions` page; the Devices & permissions page stays reachable from Settings.

## R7. Notifications
- **Decision**: ask `Notifikasi app` when the user sets a reminder (agenda event reminder, to-do due reminder, debt
  reminder) — at the point the reminder is saved; refused → the item saves, a snackbar says reminders won't ring.
