# Implementation Plan: Instant Sidebar Navigation & Background Cache Sync

**Branch**: `feat/debug-network-log` | **Date**: 2026-12-08 | **Spec**: [spec.md](spec.md)

**Input**: `specs/038-instant-sidebar-navigation/spec.md`; design `docs/superpowers/specs/2026-12-08-instant-sidebar-navigation-design.md`; task-by-task plan `docs/superpowers/plans/2026-12-08-instant-sidebar-navigation.md`.

## Summary

Eliminate sidebar navigation lag and redundant `GET` requests by combining:
1. Centralized 60-second freshness TTL, in-flight request deduplication, and write invalidation in `ApiClient`.
2. A two-layer navigation shell: outer `ShellRoute` (`HomeShell`) wrapping `StatefulShellRoute.indexedStack` (11 lazy keep-alive sidebar branches with 0 ms switching) plus sibling detail/utility routes, with `FadeAppBar` automatically supplying a `BackButton` when `GoRouter.canPop()` is true.
3. Stale-while-revalidate background sync on startup (fixing missing `automations` prefetch), branch switch (if ≥ 60 s stale), app resume, local mutations, Sora chat events (`followSora`), and pull-to-refresh (`force: true`), plus repository `changes` streams so kept-alive pages stay live.

## Technical Context

**Language/Version**: Dart/Flutter (`app/`).  
**Primary Dependencies**: `go_router` (`^18.1.5`), `dio` / `dio_cache_interceptor`, `flutter_bloc`, `material_ui`.  
**Storage**: Existing `dio_cache_interceptor` disk cache + lightweight in-memory `_fresh` map in `ApiClient` and existing repository `_memory` snapshots. No new dependencies or migrations.  
**Testing**: `flutter analyze` on touched files + affected tests (`api_client_test.dart`, `router_test.dart`, `shell_panel_test.dart`, `app_cubit_test.dart`, plus repository/cubit sync tests).  
**Constraints**: Lazy branch mounting (`preload: false`) to protect 8 GB RAM machines; read-before-write mutations bypass TTL (`force: true`); sign-out clears all caches and disposes all branches.  
**Scale/Scope**: `ApiClient`, `router.dart`, `home_shell.dart`, `edge_fade.dart`, `app.dart`, `app_cubit.dart`, `services.dart`, and the sidebar repositories/cubits/pages.

## Constitution Check

- **I. Evidence Before Conclusions**: All 3 root causes verified directly in `router.dart`, `api_client.dart`, `app.dart`, and `shell_panel_test.dart`; verification pins zero redundant GETs, preserved state, stale refresh, and sign-out cleanup in automated tests.
- **II. Smallest Complete Change**: Freshness TTL, deduplication, and prefix invalidation live once in `ApiClient`; `BackButton` fallback lives once in `FadeAppBar`; no new packages or per-repo timers.
- **III. The Owner's Privacy**: `clearCache()` and repository `forget()` wipe `_fresh`, `_inFlight`, and disk cache on sign-out; navigating to `/login` unmounts the shell and every kept-alive branch.
- **IV. One Codebase, Every Device**: Shared Dart in `app/lib/`; works on Windows/macOS/Linux desktop, Android phone, and web.
- **V. Plain Indonesian for Users**: No new user-facing technical strings.
