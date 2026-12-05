# Tasks: Sora Code

**Input**: `specs/033-sora-code/` (spec, plan, research, data-model, contracts/code-api.md, contracts/cli.md, quickstart)
Owner tags: **[BE]** backend/Rust team (sorarin worktree `../sorarin-wt-033`, sora worktree `../sora-wt-033-sora-code`), **[FE]** frontend team
(Flutter/TypeScript/Kotlin; sora worktree `../sora-wt-033-frontend`, from phase 2). Agent labels A1-A4 (MVP), B-hub, F-data, F-ui, F-l10n (later).
Tests are written by agents (constitution: one small test for non-trivial logic); only the lead runs builds/tests, once at the PR gate.
Paths: `S:` = `sorarin/server/src`. Format: `- [ ] Txxx [P?] [BE|FE] [USn] description with exact path`.

## Phase 1: Setup (lead)

- [ ] T001 [BE] Lead: create branch `033-sora-code` in sorarin, worktrees as above; record in `specs/033-sora-code/research.md` under R1: (a) OpenCode's written answer on pooled subscriptions (or "not asked"), (b) whether OpenRouter's terms allow metered resale for coding traffic, (c) whether an account-wide sign-out exists (informational)
- [ ] T002 [BE] Lead spike on a real machine, result in `specs/033-sora-code/research-spike.md`: (1) engine config injection works without touching the user's config (`OPENCODE_CONFIG_CONTENT` or private dir) with `opencode run --format json` against a local fake OpenAI-compatible server; (2) `enabled_providers` blocks other providers; (3) OpenCode CLI licence and the release to pin (version + SHA-256 per OS); (4) the OpenCode Go chat path/headers with ONE real call (if a Go key is available); (5) the QR payload accepted by the phone's approve screen (`app/lib/features/auth/data/auth_repository.dart`)
- [ ] T003 [BE] Lead: fetch live prices (`curl -s https://openrouter.ai/api/v1/models`, OpenCode console models endpoint), run ONE real DeepSeek V4.1 Flash call through the direct backend with the exact request, read `usage.cost`, then fill the example `CODE_MODELS` in `specs/033-sora-code/quickstart.md`

## Phase 2: Foundational

- [ ] T004 [BE] A1 `S:actions/code.rs`: pure logic per the Fixed interface (types, `parse_models` validation, `find_allowed`, `charge_*`, `usage_sub`, `budget_usd`, `error_body`/`message_of` with the Indonesian lines from contracts/code-api.md, `Computer` + `add_or_touch` limit 10, `valid_computer_id`)
- [ ] T005 [P] [BE] A1 same file: `CodeSse` (usage cost + token counts from a streamed reply, any chunk boundary, modelled on `S:actions/meter.rs` `SseCost`) and `Slot` + `pick_slot` (sticky, `max_users`, none free → None)
- [ ] T006 [BE] A2 `S:config/services.rs` add `CodeEnv` (env names in data-model.md); `S:services/code.rs` singleton `CodeSettings` (closed when invalid/unset, reports once); `pub mod code;` lines in `S:actions/mod.rs`, `S:services/mod.rs`, `S:http/handlers/mod.rs`; `CODE_*` names added to `S:testing.rs` env list and `S:config/sorarin.rs` secret list (keys must be redacted like `OPENCODE_API_KEY`)
- [ ] T007 [BE] A4 crate skeleton `code/Cargo.toml` (`sora-code`, edition 2024, lib + bin `sora`, deps `serde_json`, `sora-core` with `ureq`, `ureq` rustls, `workspace-hack`), `code/src/lib.rs`, add `"code"` to `members` in root `Cargo.toml`

## Phase 3: User Story 1 - `sora code` in the terminal (P1) MVP

Independent test: clean machine, paid account, `sora code`, approve on phone, agent answers in an empty folder, file edited.

- [ ] T008 [US1] [BE] A4 `code/src/login.rs`: `load_saved`, `sign_in` (QR poll per contracts/cli.md, computer registration, token file owner-only, terminal QR); tests with a fake `sora_core::Http` (pending, approved, expired, file permissions)
- [ ] T009 [US1] [BE] A4 `code/src/config.rs`: `ModelInfo`, `engine_config` producing exactly the JSON in contracts/cli.md; tests compare the JSON (main model default, `--model` override, no token elsewhere than `apiKey`)
- [ ] T010 [US1] [BE] A4 `code/src/sidecar.rs`: find `opencode` on PATH, else ask and install the pinned release with hash check (`PINNED_OPENCODE`), `launch` (TUI or `run`, config passed per T002's proven mechanism, never `--auto`, token never on the command line); tests for hash mismatch and argument building
- [ ] T011 [US1] [BE] A4 `code/src/main.rs`: `sora code`, `-p`, `usage`, `models`, `logout`, `--model` (contracts/cli.md), all text plain Indonesian; test for usage line formatting
- [ ] T012 [US1] [BE] A3 `S:http/handlers/code.rs`: `POST/GET/DELETE /code/v1/computers` (sealed blob kind `code_computers` via `accounts::save_secret`/`load_secret`), `GET /code/v1/models`, `GET /code/v1/usage` per contract; handler tests
- [ ] T013 [US1] [BE] A3 same file + `S:routes/mod.rs`: `POST /code/v1/chat/completions` gate order of contracts/code-api.md (steps 1-5, refusal bodies; relay in T016/T017), one route group inside the `app_caller` + `app_tier` group; gate tests (each refusal, nothing charged)

## Phase 4: User Story 2 - quota, main model, marked-up models (P1) MVP

- [ ] T014 [US2] [BE] A3 `S:http/handlers/code.rs`: after the relay, charge via `charge_from_*`, dispatch `RecordAiUsage { sub: usage_sub(sub), period_end, usd }` only for a call that returned usage (failed/empty stream = 0); the call that crosses the line completes; tests with a fake upstream (main 1.0, marked-up 2.0, refusal at the line)
- [ ] T015 [P] [US2] [BE] A1 `S:actions/code.rs` tests module: markup < 1 rejected, closed when quota 0 / backend unset / main model missing, model rule per tier, price math (token counts to USD), SSE chunk boundaries

## Phase 5: User Story 3 - supplier switch (P1) MVP

Independent test: same scripted prompt on both backends; both answer and both charge `code:<sub>`.

- [ ] T016 [US3] [BE] A3 `S:http/handlers/code.rs`: `openrouter` relay (key from `sorarin.keys()` `OPENROUTER_API_KEY`, `usage.include`, cost from `CodeSse`, upstream errors → `code_busy`/`code_unreachable`)
- [ ] T017 [US3] [BE] A3 same file: `opencode_go` relay (slot via `pick_slot` persisted in sealed blob `code_pool`, key cooled 60 s in memory on upstream 429, headers `User-Agent: sora/0.1` and `x-opencode-session: sora-<computer id>`, cost from tokens); disabled unless `CODE_BACKEND=opencode_go`; tests with a fake upstream
- [ ] T018 [P] [US3] [BE] A2 `S:services/code.rs` tests: valid config, each invalid config closes, quota defaults to closed, keys never in Debug output

## Phase 6: User Story 4 - desktop panel (P2, phase 2)

- [ ] T019 [US4] [BE] B-hub spike: read the remaining `opencode serve` API reference (<https://opencode.ai/docs/server/>, offset 100000+) and write `specs/033-sora-code/research-opencode-api.md`: permission request/reply routes, event stream shape, auth (`/api/pair`), session create/prompt/abort; exact JSON for each (no code)
- [ ] T020 [US4] [BE] A4 `code/src/serve.rs`: start `opencode serve --hostname 127.0.0.1 --port <free>` as a child (config as T010, random password), a small blocking client: create session, prompt, follow events, answer permission, interrupt; kill on drop; tests with a fake local server
- [ ] T021 [US4] [BE] B-hub `app/native/hub/src/actors/code.rs` and `app/native/hub/src/signals/code.rs` (fixed signals below), registration lines in `actors/mod.rs` and `signals/mod.rs`; the actor owns the `serve.rs` child
- [ ] T022 [P] [US4] [FE] F-data `app/lib/features/code/data/code_repository.dart` (signals + `GET /code/v1/usage|models|computers`), `app/test/features/code/fakes.dart`, `app/lib/features/code/bloc/code_cubit.dart` (open folder, send, permission answer, usage); cubit tests
- [ ] T023 [US4] [FE] F-ui `app/lib/features/code/view/code_page.dart` + `widgets/code_message.dart` + `widgets/code_permission_card.dart` (page skeleton, `GroupCard`, `confirm`/`toast`, `EmptyState`, `Shimmer`, quota bar, model picker; folder picker via the existing file-picker dependency), route `/code` in `app/lib/app/router.dart`, entry row (desktop only) in `app/lib/features/settings/view/settings_page.dart`
- [ ] T024 [P] [US4] [FE] F-l10n `app/lib/l10n/app_{en,id,ja,pt}.arb`: keys prefixed `code…` for every string and error code of contracts/code-api.md
- [ ] T025 [US4] [FE] F-ui `app/lib/features/code/view/computers_page.dart`: list and remove computers (`confirm(..., destructive: true)`, toast), phone and desktop, row in settings; widget tests in T026
- [ ] T026 [US4] [FE] Widget tests `app/test/features/code/code_page_test.dart`, `computers_page_test.dart`: phone 360x740 and desktop 1280x800, text scale 1.6, states loading/empty/error/used-up/permission

## Phase 7: User Story 5 - phone → desktop tasks (P3, phase 3)

- [ ] T027 [US5] [BE] A3' server `S:actions/code_jobs.rs`, `S:http/handlers/code_jobs.rs` + routes: the phase-3 endpoints of contracts/code-api.md, sealed blob `code_jobs` expiring 24 h, long poll 25 s, offline rule (no poll in 40 s), 10 min queue expiry, 300 s question timeout = deny; tests
- [ ] T028 [US5] [BE] A5 `core/src/code_task.rs` + wiring in `core/src/tools.rs`, `core/src/agent.rs`, `core/src/integrations.rs` (`check_plan`): tool `code_task(project, prompt)` offered only when the account has Sora Code; always a confirmed plan ("Kerjakan di laptop: …"); tests for plan gating and tool naming
- [ ] T029 [US5] [BE] A4 `code/src/jobs.rs`: opt-in long-poll runner using `serve.rs`; maps project name → folder from `code-projects.json` (unknown → `failed` event), asks permission through `ask` events, never `--auto`; tests with a fake server
- [ ] T030 [US5] [FE] F-ui desktop "Terima tugas dari HP" toggle and project registry (add folder with a name, remove) on `app/lib/features/code/view/code_page.dart` sibling `projects_section.dart`; widget test
- [ ] T031 [US5] [FE] F-ui phone card `app/lib/features/chat/view/widgets/code_task_card.dart` (progress, question with Konfirmasi / Batal, result) and activity labels for `activity.code.*` where `activity.*` codes are mapped; l10n via T024 file; widget test

## Phase 8: User Story 6 - IDE launchers (P3, phase 4)

- [ ] T032 [US6] [FE] Spike: does OpenCode offer an editor protocol (ACP) worth using? Result in `specs/033-sora-code/research-ide.md`; default stays "launch `sora code` in the IDE terminal"
- [ ] T033 [P] [US6] [FE] `ide/vscode/package.json`, `ide/vscode/src/extension.ts`: command "Sora Code: Start" opens a terminal at the workspace folder and sends `sora code`; install hint when `sora` is missing; one small test
- [ ] T034 [P] [US6] [FE] `ide/jetbrains/` tool-window action running `sora code` in the IDE terminal for the project base path

## Phase 9: Polish

- [ ] T035 [BE] A4/A1 `cargo hakari generate` (new crate), `cargo tree -i openssl-sys --target aarch64-linux-android` in `app/native/hub` matches nothing, `rg -n "OPENCODE|sk-|Bearer " code/ specs/` shows no key; docs: env table in sorarin README/AGENTS (`CODE_*`) and a "Sora Code" section in sora `README.md`
- [ ] T036 [FE] Style check: the `rg` line from `docs/ui-style-guide.md` over changed Dart files prints nothing; `flutter analyze` on touched files
- [ ] T037 Lead: quickstart automated + manual run, owner decision on the ToS blocker recorded, PRs in both repos

## Fixed interface between agents

### Rust (server) - A1 defines in `S:actions/code.rs`, A2 and A3 only call

```rust
use crate::actions::tiers::Tier;
#[derive(Clone, Debug, serde::Deserialize)]
pub struct CodeModel { pub id: String, pub name: String, pub openrouter: Option<String>, pub opencode_go: Option<String>,
                       pub in_usd_per_m: f64, pub out_usd_per_m: f64, pub markup: f64, pub min_tier: Tier }
#[derive(Clone, Copy, PartialEq, Eq, Debug)] pub enum Backend { OpenRouter, OpencodeGo }
impl Backend { pub fn from_env(s: &str) -> Option<Backend> }                 // "openrouter" | "opencode_go"
pub fn parse_models(json: &str, main: &str) -> Result<Vec<CodeModel>, String>; // validation of data-model.md
pub fn upstream_name(m: &CodeModel, b: Backend) -> Option<&str>;
pub fn offered(models: &[CodeModel], tier: Tier, b: Backend) -> Vec<&CodeModel>;
pub fn find_allowed<'a>(models: &'a [CodeModel], tier: Tier, b: Backend, requested: Option<&str>, main: &str) -> Option<&'a CodeModel>; // None => code_model_not_allowed; None/"" requested => main
pub fn charge_from_reported(m: &CodeModel, reported_usd: f64) -> f64;       // x markup
pub fn charge_from_tokens(m: &CodeModel, prompt: u64, completion: u64) -> f64; // price math x markup
pub fn usage_sub(sub: &str) -> String;                                       // "code:<sub>"
pub struct Quotas { pub free: f64, pub pro: f64, pub max: f64, pub ultra: f64 }
pub fn budget_usd(q: &Quotas, tier: Tier) -> f64;
pub fn message_of(code: &str) -> &'static str;
pub fn error_body(code: &str, reset: Option<&str>) -> serde_json::Value;     // OpenAI error shape of the contract
#[derive(Default)] pub struct CodeSse { pub cost: Option<f64>, pub prompt: Option<u64>, pub completion: Option<u64> }
impl CodeSse { pub fn push(&mut self, chunk: &[u8]) }
#[derive(Clone, serde::Serialize, serde::Deserialize)] pub struct Slot { pub key_index: usize, pub users: Vec<String> }
pub fn pick_slot(slots: &mut Vec<Slot>, sub: &str, keys: usize, max_users: usize) -> Option<usize>; // key_index
#[derive(Clone, serde::Serialize, serde::Deserialize)] pub struct Computer { pub id: String, pub name: String, pub created_at: i64, pub last_seen: i64 }
pub fn valid_computer_id(id: &str) -> bool;                                  // 16 hex
pub fn add_or_touch(list: &mut Vec<Computer>, id: &str, name: &str, now: i64) -> Result<(), &'static str>; // Err("code_computer_limit")
```

### Rust (server) - A2 defines in `S:services/code.rs`

```rust
pub struct CodeSettings { pub backend: Option<Backend>, pub models: Vec<CodeModel>, pub main: String, pub quotas: Quotas,
                          pub keys: Vec<String>, pub max_users: usize }
impl CodeSettings { pub fn open(&self) -> bool }  // backend set, models valid, main model present, (opencode_go => keys non-empty)
// registered as a container singleton like `Tiers` (S:services/tiers.rs:52-74); handlers take `Inject<CodeSettings>`
```
`CodeSettings` implements `Debug` without the keys.

### Rust (client) - A4: signatures in contracts/cli.md (`Saved`, `load_saved`, `sign_in`, `ModelInfo`, `engine_config`, `launch`).

### Desktop actor signals (B-hub defines in `app/native/hub/src/signals/code.rs`, F-data consumes, phase 2)

```rust
// Dart -> Rust
pub struct CodeOpen { pub folder: String }                 // starts serve.rs session
pub struct CodeSend { pub text: String, pub model: Option<String> }
pub struct CodeAnswer { pub permission_id: String, pub allow: bool }
pub struct CodeStop {}
// Rust -> Dart
pub struct CodeEvent { pub kind: String /* message|tool|diff|permission|done|error */, pub text: String, pub id: String }
pub struct CodeState { pub running: bool, pub folder: String, pub error: Option<String> /* plain Indonesian key: code_not_available|code_quota_exceeded|... */ }
```
(Dart classes are generated by rinf: F-data uses them as generated; names above are fixed.)

### Dart repository (F-data, consumed by F-ui)

```dart
abstract class CodeRepository {
  Future<CodeUsage> usage();                    // {available, percent, reset(DateTime?), main}
  Future<List<CodeModelInfo>> models();         // {id, name, main, markup}
  Future<List<CodeComputer>> computers();       // {id, name, createdAt, lastSeen}
  Future<void> removeComputer(String id);
  Stream<CodeEventModel> events();              // from CodeEvent signals
  void open(String folder); void send(String text, {String? model}); void answer(String permissionId, bool allow); void stop();
}
```
Errors are thrown as `CodeError(code)` where `code` is the contract's code string; F-l10n owns the mapping keys `codeError<Code>`.

## File ownership (no two agents edit the same file)

A1 `S:actions/code.rs`. A2 `S:config/services.rs`, `S:services/code.rs`, `S:services/mod.rs`, `S:actions/mod.rs`, `S:http/handlers/mod.rs`, `S:testing.rs`, `S:config/sorarin.rs`. A3 `S:http/handlers/code.rs`, `S:routes/mod.rs` (A3' for `code_jobs*` later). A4 `code/**`, root `Cargo.toml`. A5 `core/src/code_task.rs` + its three wiring files. B-hub `app/native/hub/src/actors/code.rs`, `signals/code.rs`, `actors/mod.rs`, `signals/mod.rs`. F-data `app/lib/features/code/data/**`, `bloc/**`, `app/test/features/code/fakes.dart`. F-ui `app/lib/features/code/view/**`, `widgets/**`, `router.dart`, `settings_page.dart`, chat card. F-l10n the four ARB files only.

## Dependencies

T001-T003 (lead) run while T004-T007 start (they do not depend on the spike except T010 and the CLI engine config, which wait for T002).
T004→T005→T015 (A1); T006→T018 (A2); T012-T014, T016-T017 (A3) need A1's and A2's signatures only (fixed above), not their code; T007→T008→T009→T010→T011 (A4).
Phase 6 starts after the MVP gate; T019 first, then T020/T021 and T022-T026 in parallel against the fake repository. Phase 7 needs Phase 6's `serve.rs`. Phase 8 needs only the shipped `sora` binary.

## Parallel examples

MVP: A1 (T004,T005) ‖ A2 (T006) ‖ A4 (T007-T009) ‖ A3 (T012-T013 against the fixed signatures); T010/T011 and T014/T016/T017 after the spike/signatures settle.
Phase 2: B-hub (T021) ‖ F-data (T022) ‖ F-l10n (T024) ‖ F-ui (T023, T025).

## Implementation strategy

MVP = Phases 1-5: CLI + server surface + supplier switch (US1-US3). Gate: quickstart automated run and the manual run on both backends; the production switch to `opencode_go` stays off until the owner records approval (T037). Then phase 2 (panel and computers list), phase 3 (phone tasks), phase 4 (IDEs).
