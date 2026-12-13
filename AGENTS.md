# Agent notes

- To test sign-in or onboarding as a brand-new user, follow `docs/reset-state.md` exactly. It covers Android app
  data, desktop preferences + keyring, and deleting the account's server settings (an existing voiceprint
  otherwise skips the onboarding voice step). Back up first; the doc includes restore commands.
- No duplicate code (constitution IV): logic lives once, on the server or in shared Dart
  (`app/lib/features/assistant/engine/`); phone, desktop and web hold only device-specific code (mic, speaker,
  screen, OS). Before writing logic for one platform, look for it in the others and move it to the shared layer
  instead of copying it.
- `main` is protected: commit on a branch, open a PR, merge through it. No direct pushes.
- After a PR merges, delete its branch locally and on origin and remove its worktree in the same step
  (`gh pr merge <n> --merge --delete-branch`, `git branch -D`, `git worktree remove`). At rest only `main` and branches
  with live unmerged work remain. Prove the work is in main first (`git cherry origin/main <branch>` has no `+`).
- When resolving PR review comments, load the `resolving-review-comments` skill: read every thread, fix or answer each finding, reply with the commit, then resolve. Never resolve an unaddressed thread.
- Commit messages follow Conventional Commits (`feat(app): ...`, `fix(app): ...`, `ci: ...`), enforced by a
  husky `commit-msg` hook (commitlint). Run `npm install` once in the repo root after cloning to install the hook.
- Subagents: use them for independent, parallelizable work when faster. Run the smallest capable model, never larger than the parent (Opus 5.5 → Sonnet 5.5; DeepSeek V4 Pro → DeepSeek V4.1 Flash; Sonnet 5.5 → same; DeepSeek V4.1 Flash → same). Each prompt states name, role, context, goal, constraints, verification and report; review every result yourself.
- Tell every subagent that skills are available and must be used: it should invoke the relevant skill (OpenCode `skill` tool) before working, including the skills in `.agents/skills/` and any other installed skill. Never assume a subagent knows the framework or the project conventions.
- Match the model to the job: read-only file checks, searching and reconnaissance use the provider's lowest tier (Claude → Haiku, DeepSeek → V4.1 Flash 1017); implementation and execution default to DeepSeek V4.1 Flash 1017, with Sonnet 5.5 as fallback when it is unavailable. Never spend the parent's high tier on plain file reading.
- DeepSeek V4.1 Flash 1017 is reachable through the OpenCode CLI on the Go subscription; run the executor default there and use Sonnet 5.5 only when it is unavailable.
- Depth: at most 3 levels total (root → subagent → sub-subagent); the bottom level reports back and must not spawn further. A child may split only when its files are independent and its task is smaller than the parent's remaining work. One file/module has one owner at each level, and the parent owns integration and reviews every child result.
- Subagents run no tests and no builds of any kind (`flutter test`, `flutter run/build`, gradle, suites), not even one file: they write or adjust tests and list the commands; the parent runs them once at the PR gate after integrating their work.
- Subagent checks while working are static only: `rtk tsc`, `flutter analyze` on touched files, scoped lint, `rg`.
- Builds on this laptop (8 GB / 4 threads): to show app changes on the phone, keep one `flutter run -d <phone>`
  attached and hot reload/restart Dart edits (an incremental arm64-only rebuild took 76 s).
- **Before ANY build (`flutter run`, APK), re-read these build rules and apply them to that exact command.**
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
  only arm64 — all three ABIs triples the build time:
  `cd app/android && ./gradlew assembleRelease -Ptarget-platform=android-arm64 -x lintVitalAnalyzeRelease
  -x lintVitalRelease -x lintVitalReportRelease` (`bundleRelease` for Play).
  (`flutter build apk` fails in `url_launcher`'s release lint, a lint crash seen on JDK 17; `JAVA_HOME` is set
  user-wide to Temurin JDK 25). Install with `adb install -r app/build/app/outputs/apk/release/app-release.apk`
  (keeps app data; never uninstall).
- CI changes (`.github/workflows/android-release.yml`): run the job locally first with `tools/ci-local/` (clean
  ubuntu:24.04 in Docker, same steps) and merge only after it ends with `CI-LOCAL: PASS`.
- Disk: the project must not grow with every iteration (measured 2026-12-04: 7.8 GB free, ~30 GB of it leftovers).
  - Windows builds: `firebase_core` downloads and extracts its 9.2 GB C++ SDK into each checkout's `build/windows`
    unless the user env var `FIREBASE_CPP_SDK_DIR` points to a 14.1.0 SDK (machine setup:
    `~/.cache/firebase-cpp-sdk-14.1.0/firebase_cpp_sdk_windows`). The log line `Found Firebase SDK version` means it
    is reused; a `firebase_cpp_sdk_windows_*.zip` download means the variable is missing (a shell started before it
    was set).
  - A killed `flutter run`/`flutter test` leaves `%TEMP%\flutter_tools.*` (~260 MB each); `dev-disk-gc` removes those
    older than a day. Quit `flutter run` with `q` when you can.
  - After a PR merges, remove its worktree (above): a worktree left behind keeps its `app/build` too.
- Google scopes, AI providers/models, the privacy policy, Google-feature marketing copy, and anything sent to Google's
  OAuth/Workspace AI review: load the `google-oauth-ai-compliance` skill first and keep the app compliant by default
  (smallest scope per feature, `data_collection: deny` on every request that can carry Google data, revoke on the
  last uninstall, reviewer account allowlisted in `FREE_SUBS`). Check every claim against code and live data before
  it goes to Google.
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
