# Baseline before 035 (Rust app, main @ 757b76f)

- CI `android-release.yml` run 47530396328 (2026-12-05): build job 8 min 37 s (with rust-cache), of which the
  Rust hub (cargokit, arm64) is the bulk; rust-cache download alone 258 MB.
- Local incremental arm64 `flutter run` rebuild touching Rust: 76 s (AGENTS.md); worst case (cargokit adding
  x86/x64 debug ABIs) 25+ min.
- Release APK size: no release APK on disk and CI keeps no artifact. Measured at T033 by building
  `assembleRelease -Ptarget-platform=android-arm64` on 757b76f and on the Rust-free branch.
