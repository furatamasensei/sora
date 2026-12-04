# Data Model: Short Onboarding, Permissions When Needed

## Capability key (existing)
`Mikrofon`, `Lokasi`, `Notifikasi app`, `Baca notifikasi (pesan)`, `Kontak`, `Telepon`, `Kalender`,
`Tampil di atas app lain` — the keys `PhoneEngine.refreshPermissions` already reports. No new keys.

## Permission need
- `keys`: ordered list of capability keys an action requires (1–2).
- Result: `granted` (all keys granted) | `refused` (any key refused or "Not now") | `unavailable` (app not in front).
- Rule: keys already granted are dropped before the page; an empty list resolves `granted` with no UI.

## Voice offer state (new, per install)
- `voice_offered: bool` in SharedPreferences. Set when the offer is answered (record or later). Never reset by
  sign-out (the voiceprint is per account; the offer is per install).

## Onboarding steps (changed)
- Before: welcome → info → each missing permission → assistant → voice → done.
- After: welcome → done. `permissionsOnly` mode removed.
