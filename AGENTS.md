# Agent notes

- To test sign-in, pairing, or onboarding as a brand-new user, follow `docs/reset-state.md` exactly. It covers
  Android app data, desktop preferences + keyring, the board's NVS partition, and deleting the account's server
  settings (an existing voiceprint otherwise skips the onboarding voice step). Back up first; the doc includes
  restore commands.
- `main` is protected: commit on a branch, open a PR, merge through it. No direct pushes.
- Scope checks while working: `agent-test`, `rtk tsc`, scoped lint. No full builds or suites from subagents.
- Builds on this laptop (8 GB / 4 threads): **never `flutter run`** (its debug Rust build saturates the CPU,
  overheats and OOMs the running app). Use `flutter build linux --release` and run
  `app/build/linux/x64/release/bundle/yui_companion`. Cargo parallelism is capped at 2 in
  `.cargo/config.toml` (debuginfo is off for dev profiles); do not override with `-j`.
- Android APK (test phone is arm64): build only arm64 — all three ABIs triples the Rust build time:
  `cd app/android && JAVA_HOME=~/.local/opt/jdk-17 ./gradlew assembleRelease -Ptarget-platform=android-arm64
  -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease`
  (`flutter build apk` fails in `url_launcher`'s release lint, a lint crash on JDK 17; `JAVA_HOME` is unset in
  the shell). Install with `~/Android/Sdk/platform-tools/adb install -r app/build/app/outputs/apk/release/app-release.apk`
  (keeps app data; never uninstall).
- `workspace-hack` (cargo hakari) unifies features into the Android build too. Never add a dependency whose
  features pull openssl/`native-tls` (e.g. `ort` defaults): it breaks the Android cross-compile. Use rustls
  features, run `cargo hakari generate`, and check `cargo tree -i openssl-sys --target aarch64-linux-android`
  (run in `app/native/hub`) matches nothing.
