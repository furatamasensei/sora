# Quickstart: validate location on demand

Prerequisites: phone on the debug build (`flutter run`, arm64), location permission "while in use", glasses flashed
with this firmware for story 3.

1. **No idle GPS (SC-001)**: start Sora, leave it 30 minutes (glasses connected). The location indicator never shows;
   `adb shell dumpsys location | rg org.atomiklabs.sora` lists no active request.
2. **Nearby search (SC-002)**: say "Sora, cari kafe terdekat". Log shows one `lokasi_sekarang` run, then `cari_tempat`
   with a box around the fix; results are near you. Ask again within 10 minutes: no second `lokasi_sekarang`.
3. **Glasses (SC-003)**: with no recent fix, ask the glasses for "masjid terdekat". Glasses log shows a phone call of
   `lokasi_sekarang` and a nearby answer within 10 s.
4. **Town (SC-004)**: ask "aku lagi di mana?". Sora names the reverse-geocoded town, never Sukamaju.
5. **Screen off**: lock the phone, say "Sora, cari SPBU terdekat". A fix is still taken (the foreground service) and
   the answer is nearby.
6. **Permission off**: revoke location, ask "cari apotek terdekat". Sora asks which area, no crash.

Unit checks: `cargo test -p sora-core --lib place`, `cargo test -p sora-core --lib tools`,
`flutter test test/features/assistant/location_tool_test.dart`.
