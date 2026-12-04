# Agent notes

- To test sign-in or onboarding as a brand-new user, follow `docs/reset-state.md` exactly. It covers Android app
  data, desktop preferences + keyring, and deleting the account's server settings (an existing voiceprint
  otherwise skips the onboarding voice step). Back up first; the doc includes restore commands.
- `main` is protected: commit on a branch, open a PR, merge through it. No direct pushes.
- After a PR merges, delete its branch locally and on origin and remove its worktree in the same step
  (`gh pr merge <n> --merge --delete-branch`, `git branch -D`, `git worktree remove`). At rest only `main` and branches
  with live unmerged work remain. Prove the work is in main first (`git cherry origin/main <branch>` has no `+`).
- When resolving PR review comments, load the `resolving-review-comments` skill: read every thread, fix or answer each finding, reply with the commit, then resolve. Never resolve an unaddressed thread.
- Commit messages follow Conventional Commits (`feat(app): ...`, `fix(core): ...`, `ci: ...`), enforced by a
  husky `commit-msg` hook (commitlint). Run `npm install` once in the repo root after cloning to install the hook.
- Subagents: use them for independent, parallelizable work when faster. Run the smallest capable model, never larger than the parent (Opus 5.5 → Sonnet 5.5; DeepSeek V4 Pro → DeepSeek V4.1 Flash; Sonnet 5.5 → same; DeepSeek V4.1 Flash → same). Each prompt states name, role, context, goal, constraints, verification and report; review every result yourself.
- Tell every subagent that skills are available and must be used: it should invoke the relevant skill (OpenCode `skill` tool) before working, including the skills in `.agents/skills/` and any other installed skill. Never assume a subagent knows the framework or the project conventions.
- Match the model to the job: read-only file checks, searching and reconnaissance use the provider's lowest tier (Claude → Haiku, DeepSeek → V4.1 Flash 1017); implementation and execution default to DeepSeek V4.1 Flash 1017, with Sonnet 5.5 as fallback when it is unavailable. Never spend the parent's high tier on plain file reading.
- DeepSeek V4.1 Flash 1017 is reachable through the OpenCode CLI on the Go subscription; run the executor default there and use Sonnet 5.5 only when it is unavailable.
- Depth: at most 3 levels total (root → subagent → sub-subagent); the bottom level reports back and must not spawn further. A child may split only when its files are independent and its task is smaller than the parent's remaining work. One file/module has one owner at each level, and the parent owns integration and reviews every child result.
- Subagents run no tests and no builds of any kind (`cargo build/check/test`, `flutter test`, `flutter run/build`, gradle, suites), not even one file: they write or adjust tests and list the commands; the parent runs them once at the PR gate after integrating their work.
- Subagent checks while working are static only: `rtk tsc`, `flutter analyze` on touched files, scoped lint, `rg`.
- Builds on this laptop (8 GB / 4 threads): to show app changes on the phone, keep one `flutter run -d <phone>`
  attached and hot reload/restart Dart edits (an incremental arm64-only rebuild took 76 s). Cargo parallelism
  is capped at 2 in `.cargo/config.toml` (debuginfo is off for dev profiles); do not override with `-j`.
- **Before ANY build (`flutter run`, APK, cargo), re-read these build rules and apply them to that exact command.**
  `flutter run` (debug) builds the Rust hub through cargokit, whose debug variant adds `android-x86` +
  `android-x64` on top of the device ABI: 3 full Rust builds (25+ min, GBs of disk). This has happened
  multiple times. Before `flutter run`, check the local cargokit patch is
  in place: `rg -n patched "$LOCALAPPDATA/Pub/Cache/hosted/pub.dev/rinf-8.11.0/cargokit/gradle/plugin.gradle"` must
  match (original in `plugin.gradle.orig`; re-apply after `flutter pub get` re-extracts rinf or rinf is
  upgraded). Stop it and fix the patch if the log shows `Building hub for` anything but `aarch64-linux-android`.
- **UI iteration workflow** (every UI change the owner is reviewing on the phone):
  1. Keep the one `flutter run -d <phone>` attached; after each edit run `flutter analyze` on the touched files only,
     then Dart MCP `hot_reload` (`hot_restart` when a reload is rejected or state/initState changed). The owner sees
     the result right away; do not wait on anything else first.
  2. Commit each accepted change on the feature branch right after the reload (one small Conventional Commit per
     request). No push, no PR.
  3. No tests while iterating: run the affected tests only when the owner says "test", then fix what fails.
  4. Do not drive or screenshot the phone while the owner is using it; they review it themselves.
  5. Do exactly what was asked, nothing extra. Report in a few lines what changed and that it is reloaded.
  6. Reuse the app's shared looks (`lib/app/theme.dart`, `lib/core/widgets`, e.g. `GroupCard`, `bareField`,
     `FadedScroll`) so pages stay consistent; a new shared look goes there, not into one screen.
- Release APK, only when a release build itself is needed (otherwise `flutter run`). Test phone is arm64: build
  only arm64 — all three ABIs triples the Rust build time:
  `cd app/android && FLUTTER_ROOT='C:\Users\donny\dev\flutter' ./gradlew assembleRelease -Ptarget-platform=android-arm64
  -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease` (`bundleRelease` for Play).
  **`FLUTTER_ROOT` is required**: cargokit runs Dart from `%FLUTTER_ROOT%`; without it the Rust build fails silently
  ("The system cannot find the path specified"), the build still succeeds, and the app ships without `libhub.so`
  (black screen: `dlopen failed: library "libhub.so" not found`). Check the log shows `Building hub for
  aarch64-linux-android` under `cargokitCargoBuildHubRelease`, and that `unzip -l` of the APK/AAB lists `libhub.so`.
  (`flutter build apk` fails in `url_launcher`'s release lint, a lint crash seen on JDK 17; `JAVA_HOME` is set
  user-wide to Temurin JDK 25). Install with `adb install -r app/build/app/outputs/apk/release/app-release.apk`
  (keeps app data; never uninstall).
- CI changes (`.github/workflows/android-release.yml`): run the job locally first with `tools/ci-local/` (clean
  ubuntu:24.04 in Docker, same steps) and merge only after it ends with `CI-LOCAL: PASS`.
- `workspace-hack` (cargo hakari) unifies features into the Android build too. Never add a dependency whose
  features pull openssl/`native-tls` (e.g. `ort` defaults): it breaks the Android cross-compile. Use rustls
  features, run `cargo hakari generate`, and check `cargo tree -i openssl-sys --target aarch64-linux-android`
  (run in `app/native/hub`) matches nothing.
- Cargo on Windows needs no `vcvars64.bat` and no `LIBCLANG_PATH` by hand: `~/.cargo/config.toml` (block written by
  `tools/msvc-cargo-env.ps1`, machine-local) pins the MSVC variables, and LLVM's libclang unless the shell sets its
  own, for every cargo run from any shell. Without it, build scripts that watch them (ring's `cc`, whisper-rs-sys's
  bindgen) rerun whenever a plain shell and the MSVC env alternate, rebuilding everything above them each time. Rerun
  the script after a Visual Studio or Windows SDK update.
- **Every cargo or `flutter build/run` command an agent runs starts with these two lines** (PowerShell), or it fails
  ~10 min in and the retry rebuilds whisper-rs-sys from scratch:
  ```powershell
  Remove-Item Env:LIBCLANG_PATH -ErrorAction SilentlyContinue
  $env:Path = 'C:\Program Files (x86)\Microsoft Visual Studio8\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMakein;' + $env:Path
  ```
  Why (measured 2026-12-03): Claude Code is often started from a terminal that ran `~/export-esp.ps1`, so every tool
  shell inherits esp-clang's `LIBCLANG_PATH` (process chain `bash <- claude.exe <- powershell.exe`; it is not set
  user/machine-wide or in the profile). The cargo config sets LLVM's libclang with `force = false`, so the inherited
  one wins and whisper-rs-sys's bindgen panics: `assertion left == right failed: "x86_64-pc-windows-msvc"`. And `cmake`
  is not on `PATH` outside a VS developer shell: `cmake-0.1.58 ... failed to execute command: program not found`.
  Either error in a build log means a shell skipped these lines; fix the shell, never clean `target/`.
- Cargo must never rebuild what it already built. After a change, a second `cargo check/build/test -v` of the same
  package must print no `Dirty` line. One that does is a bug to fix at its cause (features differing between
  packages → `.config/hakari.toml` platforms + `cargo hakari generate`; an env var a build script watches; a build
  script watching a file that never exists, as ort-sys did → `vendor/ort-sys`), never by cleaning `target/`.
- **Batch verification: do not run `cargo check/build/test` after every edit.** Finish a coherent change, then run ONE `cargo check` plus only the affected tests once, right before opening the PR — not before each commit. Commit freely without rebuilding; the PR is the single verification gate. The existing build is reused; iterate only when that gate fails. Run cargo from PowerShell (Git Bash's coreutils `/usr/bin/link` shadows MSVC `link.exe`, so build scripts fail to link) and run only the affected tests (`cargo test -p <pkg> --lib <module>::` or `--test <file>`).
  - Main tree: dependencies are already built. Measured on the former server crate: every test binary after a change in two
    workspace crates 82 s, with no change 2 s, 429 crates `Fresh`.
  - One target dir for everything: `~/.cargo/config.toml` sets `build.target-dir = C:\Users\donny\dev\sorarin\target`
    for every repo (sora, sorarin), worktree, snapshot and agent, so dependencies are compiled once and reused. Never
    override it (`CARGO_TARGET_DIR`, `--target-dir`) with another folder: an empty target rebuilds every dependency
    (11+ min) and keeps a second multi-GB copy. Flutter's cargokit is the one exception (rinf patch above:
    `sora\target\cargokit`, shared by every checkout).
  - Anywhere else (a git worktree, a `git archive` snapshot, a subagent with `isolation: worktree`): workspace crates
    hash by their path inside the workspace, so give each one the run compiles its own unit hash, or it overwrites
    the main tree's artifacts (no file edits):
    ```powershell
    $env:CARGO_INCREMENTAL = "0"   # a worktree builds once or twice: its incremental dir (~150 MB) is only leftover
    cargo test -p sora-core --lib net:: `
      --config "profile.dev.package.sora-core.codegen-units=255" `
      --config "profile.dev.package.workspace-hack.codegen-units=255"
    ```
    Measured: 38 s, 427 crates `Fresh`, and the main tree stayed all `Fresh` (2 s) afterwards. Add a `--config` line
    for each other workspace crate in the run's graph (`sora-host`, `desktop`, `hub`).
    Without the `workspace-hack` line the main tree's next build was `Dirty` and rebuilt for 82 s.
  - Check with `-v`: dependencies print `Fresh`, and workspace crates print `Compiling` with no `Dirty` line. A `Dirty`
    line means a workspace crate still shares the main tree's hash: stop and add its `--config` line.
- Disk: the project must not grow with every iteration (measured 2026-12-04: 7.8 GB free, ~30 GB of it leftovers).
  - Windows builds: `firebase_core` downloads and extracts its 9.2 GB C++ SDK into each checkout's `build/windows`
    unless the user env var `FIREBASE_CPP_SDK_DIR` points to a 14.1.0 SDK (machine setup:
    `~/.cache/firebase-cpp-sdk-14.1.0/firebase_cpp_sdk_windows`). The log line `Found Firebase SDK version` means it
    is reused; a `firebase_cpp_sdk_windows_*.zip` download means the variable is missing (a shell started before it
    was set).
  - Cargo never prunes its target: every worktree, feature set and `Cargo.lock` change adds new units (measured
    2026-12-04: 171 copies of `sorarin-server` in two days). The daily scheduled task `dev-disk-gc`
    (`~/.local/bin/dev-disk-gc.ps1` → `cargo-target-gc.ps1`) deletes only units no current build reaches (it walks
    the fingerprint graph from the newest 3 builds of each workspace target, plus anything built in the last 24 h),
    so the next build stays `Fresh`. Never use `cargo sweep` or `cargo clean` for space: cargo-sweep 0.8 cannot see
    cargo 1.100's `build/<crate>/<hash>/` layout, and its `--time`/`--maxsize` go by last-access times this machine
    does not record, so they delete dependencies in use.
  - A killed `flutter run`/`flutter test` leaves `%TEMP%\flutter_tools.*` (~260 MB each); `dev-disk-gc` removes those
    older than a day. Quit `flutter run` with `q` when you can.
  - After a PR merges, remove its worktree (above): a worktree left behind keeps its `app/build` too.
- Paid APIs (anything billed per call, per token, by credits or pay-as-you-go: OpenRouter, Groq, Tavily, cloud
  GPUs): never estimate a cost from memory. In order: (1) fetch the live pricing from the source
  (`curl -s https://openrouter.ai/api/v1/models`), (2) run ONE sample with the exact request and read its real
  cost (OpenRouter: `"usage": {"include": true}` → `usage.cost`), (3) only then calculate the total
  (per-sample cost × count, rejects included). Batch jobs run that one-sample step first and stop above a budget.
- Fixing a bug or a CI failure (the way Copilot fixed the Play versionCode collision in sora #48):
  - Fix the cause and keep the safeguards already there (lower bounds, collision checks); change only what produced
    the bad value.
  - Cover every way the code runs, not only the one that failed: re-runs and attempts, manual dispatch, the first run,
    an empty or missing input.
  - Validate inputs at the edge and stop with the reason (`Invalid pubspec build number: x`, a platform limit such as
    Play's versionCode cap of 2100000000) instead of passing a bad value on.
  - Prove it on the exact changed code: extract the step or function into a small harness and run the edge cases
    (attempt 1 vs 2, a tag that already exists); parse-check changed config (YAML/JSON) and run `git diff --check`.
- Merge a PR only when every check on it passes (`gh pr checks <n> --watch --fail-fast`). Main has no required checks,
  so a red PR merges silently (sorarin #128 broke main's server CI this way).
- PR descriptions fill `.github/pull_request_template.md` the way sora #48 does: Summary is one paragraph of what
  changes and why; Linked is a spec or issue, or `Not applicable: <why>`; Test plan is one bullet per command with its
  result (`` `cmd` — passed: what it showed ``), then each check not run and why; tick only checklist items that hold.
