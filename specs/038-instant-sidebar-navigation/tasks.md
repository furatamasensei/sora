# Tasks: Instant Sidebar Navigation & Background Cache Sync

**Input**: `specs/038-instant-sidebar-navigation/spec.md`, design `docs/superpowers/specs/2026-12-08-instant-sidebar-navigation-design.md`, plan `docs/superpowers/plans/2026-12-08-instant-sidebar-navigation.md`

## Core Network Cache (`ApiClient`)

- [ ] T001 Add 60 s `freshTtl`, injectable `clock`, `_fresh` cache, `_inFlight` dedup, `force` flag, `isStale()`, `invalidate()`, write auto-invalidation, and `clearCache()` cleanup in `app/lib/core/network/api_client.dart` + unit tests in `app/test/core/api_client_test.dart`

## Keep-Alive Navigation Shell

- [ ] T002 Update `FadeAppBar` (`app/lib/core/widgets/edge_fade.dart`) to render a `BackButton` when `leading == null && !canLocalPop && GoRouter.maybeOf(context)?.canPop() == true`; switch `LibraryPage` from `AppBar` to `FadeAppBar`
- [ ] T003 Convert `appRouter` (`app/lib/app/router.dart`) to two-layer shell (`ShellRoute` → `StatefulShellRoute.indexedStack` for 11 lazy sidebar branches + sibling detail/utility routes), handle `AgendaPage.initialDate` updates in `didUpdateWidget`, and trigger branch-switch stale refresh in `HomeShell` (`app/lib/features/home/view/home_shell.dart`)
- [ ] T004 Update & add router/shell widget tests (`app/test/app/router_test.dart`, `app/test/features/home/shell_panel_test.dart`) verifying 0 ms switch, preserved state, narrow `BackButton`, cross-branch push/pop, and sign-out disposal

## Background Sync, Prefetch & Cross-Page Streams

- [ ] T005 Add `force` parameter to repository `fetch()` methods, `force: true` on read-before-write (`TodoRepository.update`/`deleteTag`, `SessionsRepository.setArchived`), cross-prefix `invalidate(...)` calls (`MemoryRepository`, `IntegrationsRepository`, `ByokRepository`, `SubscriptionRepository`, `AgendaRepository.syncGoogle`), and `Stream<void> get changes` + `followSora` hooks (`TodoRepository`, `FinanceRepository`, `NotesRepository`, `AutomationsRepository`, `LibraryRepository`, `MemoryRepository`, `IntegrationsRepository`, `ConnectorsRepository`, `SessionsRepository`)
- [ ] T006 Wire `automations: s.automations` and `AppLifecycleState.resumed` → `_app.refreshStale()` in `app/lib/app/app.dart` and `app/lib/app/app_cubit.dart`; wire new `followSora` subscriptions in `app/lib/app/services.dart`
- [ ] T007 Subscribe kept-alive Cubits & pages (`AgendaCubit`, `TodoListsCubit`, `NotesCubit`, `FinanceCubit`, `AutomationsCubit`, `IntegrationsCubit`, `ConnectorsCubit`, `MemoryCubit`, `LibraryPage`, `ArchivePage`, `SessionList`, `ProfilePage`) to repository `changes` / `last` and pass `force: true` from `RefreshIndicator`s
- [ ] T008 Add tests for `AppCubit` (`automations` prefetch/signOut + `refreshStale()`), cross-page sync, and `force: true` refresh (`app/test/app/app_cubit_test.dart` and affected feature tests)

## Verification Gate

- [ ] T009 Run `flutter analyze` on all touched files and run affected `flutter test` targets
