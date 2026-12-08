# Instant Sidebar Navigation & Background Cache Sync

Design (2026-12-08). App: sora (`app/`). Server: unchanged.

## Intent

Switching between sidebar menus on desktop (and opening top-level pages on mobile) currently feels sluggish and fires fresh `GET` requests on every tap. We want sidebar navigation to feel instantaneous (0 ms transition, zero spinner flashes, preserved scroll/tab/filter state) while keeping data reliably up to date in the background without redundant network traffic.

## Root causes verified in code

1. **Full widget rebuild + ~300 ms route animation on every tap:** `app/lib/app/router.dart` uses a plain `ShellRoute` with `GoRoute(builder: ...)`. Every sidebar tap disposes the active page, Cubit, and scroll state, then constructs the next page from scratch with the default `MaterialPage` transition.
2. **Unconditional network `GET` on every page open:** `ApiClient` (`app/lib/core/network/api_client.dart`) uses `CachePolicy.refreshForceCache` (network-first). Even though `AppCubit._ready()` prefetches repositories at startup and repositories keep in-memory `snapshot`s, every mounted page still creates a fresh Cubit and calls `load()` / `_paged.more()` / `_repo.quota()`, firing live `GET` requests and emitting twice (`cached()` then `fetch()`).
3. **Missing prefetch & cross-page sync gaps:** `app/lib/app/app.dart` omits `automations: s.automations` when creating `AppCubit` (so `/automations` is never prefetched and never cleared on sign-out); `SessionsRepository` archived page is not warmed; only `AgendaRepository` emits a `changes` stream for cross-page updates, and only Todo/Agenda/Finance call `followSora(...)`.

## Goals, Non-Goals & Anti-Goals

- **Goals:**
  - Switching between sidebar menus on expanded layouts is instantaneous (0 ms, no transition animation, no widget recreation after first visit).
  - Scroll position, active tab, and filter state on each sidebar page persist when switching menus.
  - Clicking through sidebar menus within the 60-second freshness window fires **zero** redundant `GET` requests.
  - Data stays fresh automatically via stale-while-revalidate background sync: on startup, when TTL (60 s) expires, on app resume, after local mutations, after Sora chat tool events, and on manual pull-to-refresh (`force: true`).
  - Narrow (phone) layout retains normal back-navigation behavior while benefiting from the same freshness cache and background sync.
- **Non-Goals:**
  - Server-side changes, WebSockets/SSE push outside existing chat events, or new local database engines (keep existing `dio_cache_interceptor` disk cache + in-memory snapshots).
  - Pre-rendering every hidden sidebar branch at startup (`preload: false` stays default to protect RAM on 8 GB dev/user machines).
- **Anti-Goals:**
  - Showing stale/empty data after the user mutates an item or Sora edits something in chat.
  - Leaking cached data or kept-alive pages across sign-out / account switch.
  - Breaking pull-to-refresh (manual refresh must always hit the server).

## Approaches considered

1. **Keep-alive sidebar (`StatefulShellRoute.indexedStack`) + centralized 60 s TTL cache & background sync (Chosen).**
   - Converts `ShellRoute` into `StatefulShellRoute.indexedStack` with lazy branches (`preload: false`) for sidebar destinations; adds a 60 s freshness TTL + in-flight deduplication + prefix invalidation directly in `ApiClient`; wires repository `changes` streams + `AppLifecycleState.resumed` background refresh.
   - *Trade-off:* True 0 ms switching with preserved scroll/tab/filter state; slightly higher memory as branches are visited (bounded by lazy mounting), requires cross-page sync streams so kept-alive branches reflect edits from Chat or sibling pages.
2. **`NoTransitionPage` without keep-alive + TTL cache & background sync.**
   - Avoids keeping visited pages in RAM, eliminates transition lag and redundant GETs, but still tears down and rebuilds widget trees on every tap and resets scroll/tab/filter state. Rejected because user chose preserved state and 0 ms switching.

## Architecture & How

### 1. Centralized Freshness Cache & Dedup in `ApiClient`

File: `app/lib/core/network/api_client.dart`

- Add injectable `Duration freshTtl = const Duration(seconds: 60)` and `DateTime Function() clock = DateTime.now` (defaults preserve existing callers; tests inject fake clock).
- Maintain two lightweight in-memory maps keyed by request `path`:
  - `_fresh`: `Map<String, ({ApiResponse response, DateTime at})>` — last successful network `GET` response (`ok == true` and `!fromCache`) and its timestamp.
  - `_inFlight`: `Map<String, Future<ApiResponse>>` — deduplicates concurrent network `GET`s for the same `path` so simultaneous prefetch + page open share one HTTP call.
- Extend `get(String path, {bool cachedOnly = false, bool force = false})`:
  - `cachedOnly == true`: unchanged (reads disk cache only; returns in-memory `_fresh[path]` first if present to avoid disk I/O).
  - `!force` and `_fresh[path]` exists and `clock().difference(entry.at) < freshTtl`: return `entry.response` immediately with zero network request (`debugLog('api', 'GET $path → ${entry.response.status} (fresh)')`).
  - Otherwise (cold, expired > 60 s, or `force == true`): join existing `_inFlight[path]` if present (unless `force == true` and we want a fresh read after mutation, in which case wait/start fresh), hit network via Dio, store in `_fresh[path]` on `ok && !fromCache`.
- Add `bool isStale(String path)` — returns `true` when `_fresh[path]` is missing or older than `freshTtl`.
- Add `void invalidate(String pathPrefix)` — removes matching entries from `_fresh` (exact match or prefix such as `/agenda`, `/notes`, `/finance`, `/automations`, `/library`, `/memory`, `/integrations`, `/connectors`, `/sessions`, `/keys`, `/referral`, `/quota`, `/payments`, `/prefs`).
- Automatic invalidation on writes: `send(method, path, ...)` and `upload(path, ...)` automatically call `invalidate(_prefixOf(path))` when the write succeeds (`r.ok`), where `_prefixOf` maps the first path segment (e.g. `PUT /agenda` → `/agenda`, `POST /notes/x` → `/notes`, `POST /sessions/x/archive` → `/sessions`, `POST /automations/x` → `/automations`, `PUT /finance` → `/finance`).
- `clearCache()` clears `_fresh`, `_inFlight`, and `_store.clean()`.

### 2. Keep-Alive Sidebar Navigation (Two-Layer Shell)

Files: `app/lib/app/router.dart`, `app/lib/features/home/view/home_shell.dart`, `app/lib/features/home/view/widgets/home_drawer.dart`, `app/lib/core/widgets/edge_fade.dart`

- Keep the outer `ShellRoute` rendering `HomeShell` (`HomeDrawer` beside `child` on expanded layouts) so every signed-in page—including detail and utility routes—stays inside the desktop panel frame and `router_test.dart` (`isA<ShellRoute>()`) holds.
- Inside that `ShellRoute`, place a `StatefulShellRoute.indexedStack` with 11 lazy branches (`preload: false`) for the persistent sidebar workspaces:
  - Branch 0 (`/`): `HomePage`
  - Branch 1 (`/agenda`): `AgendaPage`
  - Branch 2 (`/todo`): `TodoListsPage`
  - Branch 3 (`/notes`): `NotesPage`
  - Branch 4 (`/finance`): `FinancePage`
  - Branch 5 (`/library`): `LibraryPage`
  - Branch 6 (`/integrations`): `IntegrationsPage`
  - Branch 7 (`/automations`): `AutomationsPage`
  - Branch 8 (`/archive`): `ArchivePage`
  - Branch 9 (`/profile`): `ProfilePage`
  - Branch 10 (`/settings`): `SettingsPage`
- Keep detail routes and ephemeral utility pages as sibling `GoRoute`s on the outer `ShellRoute` navigator (same URLs as today):
  - `/search`, `/notifications`, `/todo/list`, `/todo/task`, `/notes/edit`, `/integrations/connectors/:id`, `/integrations/:id`, `/file`, `/permissions`, `/memory`, `/keys`, `/instructions`, `/credits`, `/referral`, `/plan`, `/link-computer`.
  - This allows `context.push(...)` from any branch (e.g., Search/Notifications → `/todo/list` or `/notes/edit`, Chat → `/memory`, Profile → `/credits`, Settings → `/plan`) to push cleanly on top of the active branch with normal back-navigation, while `/search` and `/notifications` mount fresh on each open (so `NotificationsPage` always recomputes & calls `markRead` for `RemindersBadge`, and `SearchPage` always reads fresh snapshots).
- **Expanded vs. Narrow navigation & `BackButton`:**
  - `openPage(context, path)` keeps `context.go(path)` on expanded layouts (0 ms `IndexedStack` branch switch, `router.canPop() == false`, no `BackButton`) and `context.push(path)` on narrow/phone layouts (normal back stack).
  - In `FadeAppBar` (`app/lib/core/widgets/edge_fade.dart`, and migrate `LibraryPage` from `AppBar` to `FadeAppBar`), when `leading == null`, `!(ModalRoute.of(context)?.impliesAppBarDismissal ?? false)`, and `GoRouter.maybeOf(context)?.canPop() == true`, render `BackButton(onPressed: () => router.pop())`. This automatically restores the `BackButton` for narrow `push` onto a sibling branch AND cross-branch `context.push` (e.g., Profile → Settings, Agenda → Integrations) with zero per-page boilerplate.
- **Deep link / `extra` updates on kept-alive branches:** `AgendaPage` receives `initialDate`; when already mounted and navigated to with a new `initialDate`, `didUpdateWidget` calls `cubit.selectDate(newDate)`.
- **Sign-out / account switch:** Navigating to `/login` leaves the outer `ShellRoute`, disposing `HomeShell`, `StatefulShellRoute`, and all branch navigators/Cubits completely.

### 3. Background Stale-While-Revalidate Sync & Cross-Page Updates

Files: `app/lib/app/app.dart`, `app/lib/app/app_cubit.dart`, `app/lib/app/services.dart`, repositories & cubits.

- **Startup prefetch fixes:**
  - Wire `automations: s.automations` into `AppCubit` in `app.dart`, and call `_automations?.forget()` in `AppCubit.signOut()`.
  - Keep existing parallel `prefetch()` calls in `AppCubit._ready()`; also warm `SessionsRepository` archived page (`_sessions?.page(archived: true)`) lazily or alongside startup.
- **Branch activation stale refresh:**
  - When the active sidebar branch changes in `HomeShell`, check freshness for that branch's repository (via `api.isStale(...)`). If fresh (< 60 s): do nothing (0 GETs). If stale (≥ 60 s): trigger silent background `fetch()` (stale-while-revalidate: UI stays visible, updates smoothly when response arrives).
- **App resume background refresh:**
  - In `SoraApp`, wire `AppLifecycleListener(onResume: ...)` (enabled in all build modes, not only `kDebugMode`) to call `_app.refreshStale()`, which silently re-fetches only repositories whose endpoints are stale (≥ 60 s) when `phase == AppPhase.ready`.
- **Manual pull-to-refresh (`force: true`):**
  - Repository `fetch({bool force = false})` forwards `force` to `api.get(path, force: force)`.
  - `RefreshIndicator.onRefresh` on every page calls `load(force: true)` / `refresh(force: true)` so pulling to refresh ALWAYS bypasses the 60 s TTL and fetches live data from the server.
- **Cross-page & Sora chat sync (`changes` stream):**
  - Add lightweight `Stream<void> get changes` (broadcast) to repositories that don't have one yet (`TodoRepository`, `FinanceRepository`, `NotesRepository`, `AutomationsRepository`, `LibraryRepository`, `MemoryRepository`, `IntegrationsRepository`, `ConnectorsRepository`), emitting whenever `fetch()` updates `_memory` or a local mutation succeeds.
  - Wire `followSora(chatTransport.events)` for `NotesRepository` (`catatan`), `AutomationsRepository` (`otomasi`), `LibraryRepository` (`buat_gambar`, `slides_create`), and `MemoryRepository` (`memori`) alongside existing Todo, Agenda, and Finance — each calling `fetch(force: true)` on relevant Sora tool events.
  - Kept-alive Cubits (`AgendaCubit`, `TodoListsCubit`, `NotesCubit`, `FinanceCubit`, `AutomationsCubit`, `IntegrationsCubit`, `ConnectorsCubit`) subscribe to their repository's `changes` stream and update state from `_repo.snapshot` when notified (no spinner, no extra GET).
  - `AgendaCubit` subscribes to both `_agenda.changes` AND `_todo.changes` so editing a dated task on `/todo` immediately updates `/agenda` without reloading.

## Constraints & Verification

- **Constitution I (Evidence):** Measure/verify via debug network log (`api ▸ GET ...`) and unit/widget tests that:
  1. Switching across all sidebar tabs within 60 s emits **0** network GETs.
  2. Branch widget state (scroll/tab/filter) is preserved across switches.
  3. After 60 s (fake clock), returning to a tab or resuming the app triggers 1 background GET without showing a loading state.
  4. Pull-to-refresh (`force: true`) and Sora chat events bypass TTL and update kept-alive pages.
  5. Sign-out clears `_fresh`, `_inFlight`, disk cache, and unmounts all branches.
- **Constitution II (Smallest Complete Change):** Freshness TTL, deduplication, and write invalidation live once in `ApiClient`; no per-repository TTL timers.
- **Constitution IV (One Codebase, Every Device):** Shared Dart in `app/lib/`; works on desktop (Windows/macOS/Linux), Android, and web.

## Settled after the builder's review (our calls)

1. **Two-layer shell for cross-branch pushes & utility pages:** Outer `ShellRoute` (`HomeShell`) wraps a `StatefulShellRoute.indexedStack` (11 persistent sidebar branches) plus sibling detail/utility routes (`/search`, `/notifications`, `/todo/list`, `/todo/task`, `/notes/edit`, `/integrations/:id`, `/integrations/connectors/:id`, `/file`, `/memory`, `/keys`, `/plan`, `/credits`, `/referral`, `/permissions`, `/instructions`, `/link-computer`). `/search` and `/notifications` mount fresh on open so reminders always mark read and search snapshots stay current.
2. **Narrow (phone) & cross-branch `BackButton`:** `openPage` keeps `context.push` on narrow layouts; `FadeAppBar` (plus migrating `LibraryPage` to `FadeAppBar`) automatically renders `BackButton(onPressed: () => router.pop())` whenever local `canPop` is false but `GoRouter.maybeOf(context)?.canPop() == true`.
3. **Non-Cubit kept-alive pages (`LibraryPage`, `ArchivePage`, `ProfilePage`):**
   - `LibraryRepository` and `SessionsRepository` gain `Stream<void> get changes`; `LibraryPage` listens to re-seed `_paged`/`_decks` and adds `RefreshIndicator` (`force: true`); `ArchivePage` and `SessionList` listen to `SessionsRepository.changes` so archive/restore/delete stays synced across both.
   - `ProfilePage` (`_Subscription`) reacts to `SubscriptionRepository.last` (`ValueNotifier`) rather than a one-shot initState future.
   - `MemoryCubit` also listens to `MemoryRepository.changes`.
4. **Cross-prefix cache invalidation & query-string keys:** `ApiClient.send()`/`upload()` automatically invalidate their first path segment; repositories with cross-prefix side effects explicitly call `_api.invalidate(...)` on write (`MemoryRepository` → `/prefs`; `IntegrationsRepository` → `/calendar/status`; `ByokRepository` → `/quota`; `SubscriptionRepository` → `/quota`, `/payments`; `AgendaRepository.syncGoogle` → `/notes`). `ApiClient.isStale(path)` matches exact path keys (including query strings like `/library?limit=30`, `/sessions/page?limit=30&archived=0`).
5. **Read-before-write safety:** `TodoRepository.update`/`deleteTag` and `SessionsRepository.setArchived` use `force: true` on their pre-write `GET` so full-document `PUT`s never overwrite recent edits from Sora or another device.

## Left to the builder

- Exact helper method names (`refreshStale`, `refreshIfStale`, `_prefixOf`) and exact tool name strings for `followSora` (verified against server tool names in codebase).
- Exact structure of unit tests (`api_client_test.dart`, `router_test.dart`, `app_cubit_test.dart`, and new sidebar navigation/sync tests).
