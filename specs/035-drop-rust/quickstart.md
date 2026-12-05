# Quickstart: validate 035 drop Rust

## Server (`../sorarin`)

- `cargo test -p server --test web_chat_tests` — device_call ends a turn; resume continues; old body still works.
- Deploy to production (owner tests).

## App (`app/`)

- `rg --files -g '*.rs' -g 'Cargo.toml'` at repo root → no output (SC-005).
- `flutter analyze` → no issues.
- `flutter test test/features/assistant/` → voice loop, barge-in, fbank, wake/VAD wrappers, device-call transport.
- `flutter run -d <phone>` (no Rust toolchain, no cargokit) → app starts; time an incremental build (SC-001).
- Release: `cd app/android && ./gradlew assembleRelease -Ptarget-platform=android-arm64` → compare APK size with the
  last Rust release (SC-002).

## Manual pass on the phone (owner, SC-003)

1. Ask "apa agenda besok?" → answer from agenda.
2. "pasang alarm jam 6" → alarm set, Sora confirms.
3. Music playing, say "hai sora" → wakes; talk over her reply → she stops.
4. Another voice says "hai sora" → treated as not the owner.
5. Live voice mode → conversation works.
