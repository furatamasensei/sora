# Instant Sidebar Navigation & Background Cache Sync Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make switching between sidebar menus instantaneous (0 ms, preserved scroll/tab/filter state, zero redundant `GET`s within 60 s) while keeping every page reliably synced via stale-while-revalidate background refresh and repository change streams.

**Architecture:** Three cohesive layers: (1) `ApiClient` owns a 60-second in-memory freshness cache (`_fresh`), in-flight request deduplication (`_inFlight`), `force: true` bypass, `isStale(path)`, and write-triggered prefix invalidation; (2) `appRouter` uses an outer `ShellRoute` (`HomeShell`) wrapping `StatefulShellRoute.indexedStack` (11 lazy keep-alive sidebar branches) alongside sibling detail/utility routes, with `FadeAppBar` automatically providing a `BackButton` whenever `GoRouter.canPop()` is true; (3) `AppCubit`, `HomeShell`, and repositories coordinate startup prefetch (including `automations`), app-resume/branch-switch stale refresh, pull-to-refresh (`force: true`), and `changes` streams so kept-alive pages reflect mutations and Sora chat events live.

**Tech Stack:** Flutter, Dart 3.14, `go_router` (^18.1.5), `dio` + `dio_cache_interceptor`, `flutter_bloc`, `mocktail`.

**Spec:** `docs/superpowers/specs/2026-12-08-instant-sidebar-navigation-design.md` & `specs/038-instant-sidebar-navigation/spec.md`

## Global Constraints

- Default `freshTtl` is `const Duration(seconds: 60)` (injectable for tests via `clock` and `freshTtl`).
- `StatefulShellBranch` uses `preload: false` (lazy mount on first visit, never eagerly mount all 11 branches at startup).
- Keep all existing routes, URL paths, and narrow/phone back-navigation contracts intact (`shell_panel_test.dart` and `router_test.dart`).
- No new packages, no server changes, no per-repository TTL timers (Constitution II & IV).
- Sign-out must clear `_fresh`, `_inFlight`, disk cache, all repositories' `forget()`, and dispose the shell + all kept-alive branches (Constitution III).
- Read-before-write mutations (`TodoRepository.update`/`deleteTag`, `SessionsRepository.setArchived`) must pass `force: true` so full-document `PUT`s never clobber recent server edits.

## Review Focus

1. **Failed or cached-fallback `GET` must NOT refresh `_fresh`:** If a network `GET` fails (`status == 0` or `>= 400`) or returns a disk fallback (`fromCache == true`), `_fresh[path]` must NOT be stamped fresh — otherwise offline/error responses would suppress retries for 60 s.
2. **In-flight deduplication error isolation & cleanup:** If an in-flight `GET` completes or throws, `_inFlight.remove(path)` must always run in `finally` so a failed request never sticks forever; `force: true` must bypass any stale `_fresh` entry and start/await a real network fetch.
3. **Cross-branch `context.push` + narrow phone `BackButton`:** Pushing `/agenda` from `/` on phone, or `/settings` from `/profile`, or `/todo/list` from `/search` must show a `BackButton` and pop back to the exact caller; desktop `context.go` must show no `BackButton`.
4. **Cross-prefix invalidation & read-before-write:** Writing `/memories` or `/settings` must invalidate `/prefs`; writing `/keys` or `/subscription` must invalidate `/quota`; writing `/integrations/...` must invalidate `/calendar/status`; `TodoRepository.update` and `SessionsRepository.setArchived` must bypass TTL before `PUT`.
5. **Kept-alive page updates without losing state:** When `AgendaPage` is already mounted and navigated to with a new `initialDate`, `didUpdateWidget` must call `cubit.selectDate`; when a repository emits `changes` (from Sora or a sibling page), kept-alive Cubits and `LibraryPage`/`ArchivePage`/`SessionList` must update data without emitting `LoadStatus.loading` or resetting filters/scroll.

---

### Task 1: Centralized Freshness TTL, Deduplication & Write Invalidation in `ApiClient`

**Files:**
- Modify: `app/lib/core/network/api_client.dart`
- Test: `app/test/core/api_client_test.dart`

**Interfaces:**
- Produces on `ApiClient`:
  - Constructor optional params: `Duration freshTtl = const Duration(seconds: 60)`, `DateTime Function() clock = DateTime.now`
  - `Future<ApiResponse> get(String path, {bool cachedOnly = false, bool force = false})`
  - `bool isStale(String path)`
  - `void invalidate(String pathPrefix)`
  - `Future<void> clearCache()` (also clears `_fresh` and `_inFlight`)
  - Auto-invalidation in `send()` and `upload()` on `r.ok` using first path segment (`_prefixOf(path)`).

- [ ] **Step 1: Write failing tests in `app/test/core/api_client_test.dart`**
  - `get returns fresh cache within 60s without hitting network` (fake clock at `t=0` → network count 1; at `t=30s` → network count still 1, same data; at `t=61s` → network count 2).
  - `get with force: true bypasses fresh cache` (at `t=10s`, `force: true` → network count 2).
  - `concurrent get calls for same path share one in-flight request` (two simultaneous `get('/notes')` → network count 1, both resolve with 200; subsequent call cleans up `_inFlight`).
  - `failed or disk-cache-fallback get does not stamp _fresh` (500 or offline fallback → `isStale(path)` remains `true`, next `get` tries network).
  - `send on ok invalidates matching path prefix including query keys` (`GET /library?limit=30` fresh → `POST /library/x` 200 → `isStale('/library?limit=30')` is `true`; `invalidate('/prefs')` invalidates `/prefs`).
  - `clearCache clears fresh timestamps and forces network on next get`.
- [ ] **Step 2: Run affected test to verify failure**
  - Run: `cd app; flutter test test/core/api_client_test.dart` (Expected: FAIL — missing `freshTtl`/`clock`/`force`/`isStale`/`invalidate`).
- [ ] **Step 3: Implement freshness cache, dedup, `isStale`, `invalidate`, and write auto-invalidation in `app/lib/core/network/api_client.dart`**
  - Add `_fresh` (`Map<String, ({ApiResponse response, DateTime at})>`) and `_inFlight` (`Map<String, Future<ApiResponse>>`).
  - In `get`: if `cachedOnly`, check `_fresh[path]` before `_cached(path)`. If `!force`, check `_fresh[path]` freshness (`_clock().difference(hit.at) < _freshTtl`) and log `GET $path → ${hit.response.status} (fresh)`. For network fetches, deduplicate via `_inFlight[path]` (if `force == false`), clean up in `finally`, and record `_fresh[path]` only when `res.ok && !res.fromCache`.
  - In `send` and `upload`: if `res.ok`, call `invalidate(_prefixOf(path))` where `_prefixOf` extracts `/<firstSegment>` (strip query string first).
  - In `invalidate(String pathPrefix)`: remove all `_fresh` keys where `k == pathPrefix || k.startsWith('$pathPrefix/') || k.startsWith('$pathPrefix?')`.
  - In `isStale(String path)`: return `true` if `_fresh[path]` is null or `_clock().difference(hit.at) >= _freshTtl`.
  - In `clearCache()`: `_fresh.clear(); _inFlight.clear(); return _store.clean();`.
- [ ] **Step 4: Run `flutter analyze lib/core/network/api_client.dart` and `flutter test test/core/api_client_test.dart`**
  - Expected: 0 analyze issues, all tests PASS.
- [ ] **Step 5: Commit**
  - `feat(app): add 60s freshness ttl, dedup, and invalidation to api client`

---

### Task 2: Two-Layer Keep-Alive Navigation Shell & Automatic `BackButton`

**Files:**
- Modify: `app/lib/core/widgets/edge_fade.dart`
- Modify: `app/lib/features/library/view/library_page.dart` (use `FadeAppBar` instead of plain `AppBar`)
- Modify: `app/lib/app/router.dart`
- Modify: `app/lib/features/home/view/home_shell.dart`
- Modify: `app/lib/features/agenda/view/agenda_page.dart` (`didUpdateWidget` for `initialDate`)
- Test: `app/test/app/router_test.dart`, `app/test/features/home/shell_panel_test.dart`

**Interfaces:**
- Consumes: `ApiClient.isStale` (from Task 1), `AppCubit.refreshLocation(String path)` (or repository lookups in `HomeShell`).
- Produces:
  - `FadeAppBar` automatically shows `BackButton(onPressed: () => router.pop())` when `leading == null`, local `impliesAppBarDismissal` is false, and `GoRouter.maybeOf(context)?.canPop() == true`.
  - `appRouter`: outer `ShellRoute` (`HomeShell`) containing `StatefulShellRoute.indexedStack` (11 lazy branches: `/`, `/agenda`, `/todo`, `/notes`, `/finance`, `/library`, `/integrations`, `/automations`, `/archive`, `/profile`, `/settings`) plus sibling `GoRoute`s (`/search`, `/notifications`, `/todo/list`, `/todo/task`, `/notes/edit`, `/integrations/connectors/:id`, `/integrations/:id`, `/file`, `/permissions`, `/memory`, `/keys`, `/instructions`, `/credits`, `/referral`, `/plan`, `/link-computer`).
  - `HomeShell`: invokes stale-check callback on `didUpdateWidget` when `widget.location` changes.

- [ ] **Step 1: Update & write failing tests in `app/test/app/router_test.dart` and `app/test/features/home/shell_panel_test.dart`**
  - In `router_test.dart`: verify all signed-in paths sit inside the outer `ShellRoute`, the 11 sidebar routes sit inside `StatefulShellRoute`, `/search` and `/notifications` and detail routes sit directly in the outer `ShellRoute`, and `/login` sits outside.
  - In `shell_panel_test.dart`: verify (1) wide switch `/` → `/agenda` → `/` preserves `Agenda` widget state (no re-init / counter or scroll kept), (2) wide switch shows no `BackButton`, (3) phone `openPage` push shows `BackButton` via `FadeAppBar` and pops back to home, (4) cross-branch push shows `BackButton` and pops back to caller.
- [ ] **Step 2: Implement `FadeAppBar` `BackButton` fallback in `app/lib/core/widgets/edge_fade.dart` and switch `LibraryPage` to `FadeAppBar`**
- [ ] **Step 3: Implement two-layer shell in `app/lib/app/router.dart`, `didUpdateWidget` stale-refresh hook in `app/lib/features/home/view/home_shell.dart`, and `initialDate` sync in `app/lib/features/agenda/view/agenda_page.dart`**
- [ ] **Step 4: Run `flutter analyze` on touched files and `flutter test test/app/router_test.dart test/features/home/shell_panel_test.dart`**
  - Expected: PASS.
- [ ] **Step 5: Commit**
  - `feat(app): keep sidebar branches alive in two-layer stateful shell`

---

### Task 3: Repository `force`, Cross-Prefix Invalidation, `changes` Streams & `followSora`

**Files:**
- Modify: `app/lib/features/todo/data/todo_repository.dart`
- Modify: `app/lib/features/finance/data/finance_repository.dart`
- Modify: `app/lib/features/agenda/data/agenda_repository.dart`
- Modify: `app/lib/features/notes/data/notes_repository.dart`
- Modify: `app/lib/features/automations/data/automations_repository.dart`
- Modify: `app/lib/features/library/data/library_repository.dart`
- Modify: `app/lib/features/memory/data/memory_repository.dart`
- Modify: `app/lib/features/integrations/data/integrations_repository.dart`
- Modify: `app/lib/features/integrations/data/connectors_repository.dart`
- Modify: `app/lib/features/chat/data/sessions_repository.dart`
- Modify: `app/lib/features/byok/data/byok_repository.dart`
- Modify: `app/lib/features/subscription/data/subscription_repository.dart`
- Modify: `app/lib/features/calendar/data/calendar_repository.dart`
- Test: affected repository tests under `app/test/features/`

**Interfaces:**
- Consumes: `ApiClient.get(..., force: ...)`, `ApiClient.isStale(...)`, `ApiClient.invalidate(...)` (Task 1).
- Produces:
  - Every repository `fetch({bool force = false})` / `load({bool force = false})` / `page({..., bool force = false})` / `quota({bool force = false})` forwards `force` to `ApiClient.get`.
  - `Stream<void> get changes` on `TodoRepository`, `FinanceRepository`, `AgendaRepository`, `NotesRepository`, `AutomationsRepository`, `LibraryRepository`, `MemoryRepository`, `IntegrationsRepository`, `ConnectorsRepository`, `SessionsRepository` (emits after `_memory` updates from network fetch or local write).
  - `followSora(Stream<({String kind, String text})> events)` on `TodoRepository`, `FinanceRepository`, `AgendaRepository`, `NotesRepository`, `AutomationsRepository`, `LibraryRepository`, `MemoryRepository` calling `fetch(force: true)`.
  - Cross-prefix `invalidate(...)` on `MemoryRepository` (`/prefs`), `IntegrationsRepository` (`/calendar/status`), `ByokRepository` (`/quota`), `SubscriptionRepository` (`/quota`, `/payments`), `AgendaRepository.syncGoogle` (`/notes`).
  - Read-before-write `force: true` in `TodoRepository.update`/`deleteTag` and `SessionsRepository.setArchived`.

- [ ] **Step 1: Add `force` forwarding, `changes` stream, `followSora` (using `force: true`), cross-prefix `invalidate`, and read-before-write `force: true` across the repositories**
- [ ] **Step 2: Add unit tests verifying `changes` emission, `force: true` on read-before-write, and cross-prefix invalidation**
- [ ] **Step 3: Run `flutter analyze` on touched repository files**
- [ ] **Step 4: Commit**
  - `feat(app): add force refresh, change streams, and cross-prefix invalidation to repositories`

---

### Task 4: Wire Startup Prefetch, App Resume Background Sync & Kept-Alive UI Subscribers

**Files:**
- Modify: `app/lib/app/services.dart` (wire `followSora` for Notes, Automations, Library, Memory)
- Modify: `app/lib/app/app.dart` (pass `automations: s.automations` to `AppCubit`; always register `AppLifecycleListener(onResume: ...)` calling `_app.refreshStale()`)
- Modify: `app/lib/app/app_cubit.dart` (add `_automations?.forget()` on `signOut()`, add `refreshStale()` and `refreshForLocation(String path)`)
- Modify: `app/lib/features/home/view/home_shell.dart` (call `context.read<AppCubit>().refreshForLocation(widget.location)` on branch switch)
- Modify: `app/lib/features/agenda/bloc/agenda_cubit.dart` (also listen to `_todo.changes`, accept `{bool force = false}` in `load()`, avoid emitting loading when snapshot exists)
- Modify: `app/lib/features/todo/bloc/todo_lists_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/notes/bloc/notes_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/finance/bloc/finance_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/automations/bloc/automations_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/integrations/bloc/integrations_cubit.dart` & `connectors_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/memory/bloc/memory_cubit.dart` (listen to `_repo.changes`, accept `{bool force = false}` in `load()`)
- Modify: `app/lib/features/library/view/library_page.dart` (listen to `_repo.changes`, add `RefreshIndicator` with `force: true`)
- Modify: `app/lib/features/chat/view/archive_page.dart` & `session_list.dart` (listen to `SessionsRepository.changes`, `force: true` on pull-to-refresh)
- Modify: `app/lib/features/auth/view/profile_page.dart` (`_Subscription` listens to `SubscriptionRepository.last`)
- Modify: `RefreshIndicator.onRefresh` callbacks in `agenda_page.dart`, `todo_lists_page.dart`, `notes_page.dart`, `finance_page.dart`, `automations_page.dart`, `integrations_page.dart`, `memory_page.dart` to pass `force: true`
- Test: `app/test/app/app_cubit_test.dart` + affected cubit/page tests

**Interfaces:**
- Consumes: Task 1–3 interfaces (`ApiClient.isStale`, repository `changes` & `fetch(force: ...)`, `HomeShell` location hook).
- Produces:
  - `AppCubit.refreshStale()`: when `state.phase == AppPhase.ready`, refreshes only stale repositories in the background (no loading UI).
  - `AppCubit.refreshForLocation(String location)`: refreshes only the stale repository(s) backing `location` when switching to a kept-alive branch.

- [ ] **Step 1: Wire `services.dart`, `app.dart`, `app_cubit.dart`, and `home_shell.dart`**
- [ ] **Step 2: Wire `changes` stream listeners and `force: true` pull-to-refresh in Cubits and `LibraryPage`/`ArchivePage`/`SessionList`/`ProfilePage`**
- [ ] **Step 3: Add tests in `app/test/app/app_cubit_test.dart` for `automations` prefetch/signOut, `refreshStale()`, and `refreshForLocation()`**
- [ ] **Step 4: Run `flutter analyze` on all modified files and run all affected `flutter test` targets**
  - Run: `cd app; flutter test test/core/api_client_test.dart test/app/router_test.dart test/app/app_cubit_test.dart test/features/home/shell_panel_test.dart` plus affected cubit/repo tests.
  - Expected: 0 analyze issues, all tests PASS.
- [ ] **Step 5: Commit**
  - `feat(app): wire background stale sync and reactive updates for kept-alive pages`
