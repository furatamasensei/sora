# Feature Specification: Instant Sidebar Navigation & Background Cache Sync

**Feature Branch**: `feat/debug-network-log` (or follow-up branch)  
**Created**: 2026-12-08  
**Status**: Approved Design  
**Design**: `docs/superpowers/specs/2026-12-08-instant-sidebar-navigation-design.md`

## User Scenarios & Testing

### User Story 1 - Instant Sidebar Tab Switching (Priority: P1)

As a Sora user on desktop (or wide window), when I click between sidebar menu items (Chat, Agenda, To-do, Notes, Finance, Library, Integrations, Automations, Archive, Profile, Settings), the page switches immediately with zero transition delay, zero loading flash, and keeps my previous scroll position, active tab, and filter selections intact.

**Independent Test**: Open the desktop shell, visit Agenda, Finance, Notes, and To-do, scroll or change active tab/filter, switch away and back, and verify the exact same state/scroll/tab is rendered immediately with zero `GET` requests fired within 60 seconds.

**Acceptance Scenarios**:
1. **Given** startup prefetch completed within the last 60 seconds, **When** the user switches across any sidebar menu items, **Then** each page renders immediately with 0 ms transition and **0** network `GET` requests.
2. **Given** the user scrolled down or selected a tab/filter on a sidebar page (e.g., Finance Debts tab or Notes folder), **When** the user switches to another sidebar menu and switches back, **Then** the previous scroll position, tab, and filter remain intact.
3. **Given** a narrow (phone) viewport, **When** the user opens a sidebar page from the drawer, **Then** the page shows a `BackButton` and tapping back returns to the previous screen as before.

### User Story 2 - Reliable Freshness TTL & Background Sync (Priority: P1)

As a user, I want my data to stay up to date automatically without blocking navigation: fresh for 60 seconds, silently refreshed in the background after 60 seconds or when returning to the app, and updated live when I edit something or when Sora modifies data in chat.

**Independent Test**: Using a fake clock in unit tests, verify `ApiClient.get` serves fresh cache within 60 s, deduplicates concurrent in-flight calls, re-fetches after 60 s, bypasses TTL on `force: true` (pull-to-refresh / read-before-write), invalidates affected paths on writes, and clears all cache on sign-out.

**Acceptance Scenarios**:
1. **Given** a `GET` succeeded 30 seconds ago, **When** `api.get(path)` is called again without `force`, **Then** the cached response is returned immediately with 0 network calls.
2. **Given** two callers invoke `api.get(path)` concurrently while cold or stale, **When** the requests overlap, **Then** only **1** HTTP request is sent and both callers receive the result.
3. **Given** 60+ seconds have elapsed since last fetch, **When** the user switches to a kept-alive sidebar branch or resumes the app (`AppLifecycleState.resumed`), **Then** the existing UI stays visible with no spinner while a background `GET` updates the data silently.
4. **Given** the user pulls to refresh on a page, **When** `RefreshIndicator` triggers `load(force: true)`, **Then** `ApiClient` bypasses the 60 s TTL and fetches fresh server data.
5. **Given** the user edits a To-do item or Sora adds an event/note/transaction/automation/memory/library item in chat, **When** the user switches to the affected kept-alive sidebar branch, **Then** the new/updated data is already reflected.

### User Story 3 - Complete Prefetch & Clean Sign-Out (Priority: P2)

As a user, opening Automations for the first time should be just as instant as Notes or Finance, and signing out must wipe every cached response and unmount all kept-alive pages so no previous account's data ever leaks.

**Acceptance Scenarios**:
1. **Given** the user is signed in, **When** `AppCubit._ready()` runs, **Then** `AutomationsRepository.prefetch()` runs alongside the other repositories.
2. **Given** the user signs out, **When** the router redirects to `/login`, **Then** `ApiClient.clearCache()`, all repositories' `forget()` (including `AutomationsRepository`), and `StatefulShellRoute` disposal clear all memory and disk state.

## Functional Requirements

- **FR-001**: `ApiClient` MUST cache successful network `GET` responses in memory for 60 seconds (`freshTtl`), deduplicate concurrent in-flight `GET`s per path, support `force: true` to bypass TTL, expose `isStale(path)` and `invalidate(pathPrefix)`, auto-invalidate the first path segment on successful writes, and clear all state in `clearCache()`.
- **FR-002**: Repositories with cross-prefix side effects (`MemoryRepository`, `IntegrationsRepository`, `ByokRepository`, `SubscriptionRepository`, `AgendaRepository.syncGoogle`) MUST invalidate their dependent read paths on write; read-before-write mutations (`TodoRepository.update`/`deleteTag`, `SessionsRepository.setArchived`) MUST pass `force: true`.
- **FR-003**: `appRouter` MUST use a two-layer shell: outer `ShellRoute` (`HomeShell`) wrapping `StatefulShellRoute.indexedStack` (11 lazy sidebar branches: `/`, `/agenda`, `/todo`, `/notes`, `/finance`, `/library`, `/integrations`, `/automations`, `/archive`, `/profile`, `/settings`) plus sibling detail/utility `GoRoute`s (`/search`, `/notifications`, `/todo/list`, `/todo/task`, `/notes/edit`, `/integrations/:id`, `/integrations/connectors/:id`, `/file`, `/memory`, `/keys`, `/plan`, `/credits`, `/referral`, `/permissions`, `/instructions`, `/link-computer`).
- **FR-004**: `FadeAppBar` (and `LibraryPage` migrated to `FadeAppBar`) MUST display a `BackButton` when `leading == null`, local `impliesAppBarDismissal` is false, and `GoRouter.maybeOf(context)?.canPop() == true`.
- **FR-005**: `AppCubit` MUST wire `automations: s.automations` for startup prefetch and `signOut()`, and expose `refreshStale()` invoked on `AppLifecycleState.resumed`.
- **FR-006**: Kept-alive pages (Cubits plus `LibraryPage`, `ArchivePage`, `ProfilePage`, `SessionList`) MUST react to repository `changes` streams (and `SubscriptionRepository.last`), and `HomeShell` MUST silently trigger stale background refresh when switching to a branch whose data is ≥ 60 s old.
- **FR-007**: `AgendaPage` MUST update its selected date via `didUpdateWidget` when navigated to with a new `initialDate` while already mounted.
