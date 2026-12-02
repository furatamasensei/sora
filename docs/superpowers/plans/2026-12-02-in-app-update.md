# In-app Update Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the Android app runs Play's immediate update whenever Play has a newer version, and can't be used until it is updated.

**Architecture:** a small `AppUpdater` port (Play behind it) and an `UpdateGate` widget around the router's child on
Android. The gate checks on start and on resume; a denied update leaves a blocking page with a retry button.

**Tech Stack:** Flutter 3.50, `in_app_update` ^5.0.0 (needs Flutter ≥3.44, Dart ^3.12).

**Spec:** `docs/superpowers/specs/2026-12-02-in-app-update-design.md`

## Global Constraints

- Android only; the desktop build never constructs a Play updater.
- Play unreachable (exception, offline, not installed from Play) → no block, no message.
- User-facing copy in plain Indonesian, no service names.

## Review Focus

- `available()` throws (debug build, sideload) → app opens normally.
- Update denied → blocking page; its button starts the update again.
- Back to the foreground after denying → the update starts again.
- A resume while a check or an update is running → no second Play flow.
- No update on resume after one was blocked (installed elsewhere) → the page goes away.

---

### Task 1: AppUpdater port and UpdateGate

**Files:**
- Create: `app/lib/features/update/app_updater.dart`
- Create: `app/lib/features/update/update_gate.dart`
- Test: `app/test/features/update/update_gate_test.dart`

**Interfaces:**
- Produces: `abstract interface class AppUpdater { Future<bool> available(); Future<bool> update(); }`;
  `class UpdateGate extends StatefulWidget { const UpdateGate({super.key, required this.updater, required this.child}); final AppUpdater updater; final Widget child; }`

- [ ] **Step 1: Write the failing tests** with a `FakeUpdater` (`bool newer`, `bool accept`, `Object? down`, `int updates`):
  - `no newer version: the app shows, no update started` → child found, `updates == 0`.
  - `Play unreachable: the app shows` → `available()` throws; child found, no blocking page.
  - `a newer version starts Play's update at once` → `updates == 1` after pump.
  - `update denied: a blocking page whose button starts it again` → text `Perbarui sekarang` found; tap → `updates == 2`.
  - `back to the foreground re-checks` → deny, then `newer = false`, send `AppLifecycleState.resumed` via
    `t.binding.handleAppLifecycleStateChanged`; blocking page gone. Then `newer = true` and resume again → `updates` grows by 1.
  - `a resume during an update starts no second one` → `update()` held on a `Completer`; resume; `updates == 1`.
- [ ] **Step 2:** `cd app; flutter test test/features/update/update_gate_test.dart` → FAIL (files missing).
- [ ] **Step 3:** Implement `AppUpdater` (doc comments only) and `UpdateGate`: `AppLifecycleListener(onResume: _check)`,
  `_check()` once in `initState`; a `_busy` flag skips overlapping checks; any exception from `available()` = no update.
  Blocked: a `Stack` of the child and a full-screen page (`Material`, title `Ada versi baru Sora`, line
  `Perbarui dulu supaya Sora tetap lancar.`, `FilledButton` `Perbarui sekarang`).
- [ ] **Step 4:** same command → PASS; `flutter analyze lib/features/update test/features/update` → no issues.
- [ ] **Step 5: Commit** `feat(app): block the app until Play's update is installed`.

### Task 2: Play updater and wiring

**Files:**
- Modify: `app/pubspec.yaml` (add `in_app_update: ^5.0.0`)
- Modify: `app/lib/features/update/app_updater.dart` (add `PlayUpdater`)
- Modify: `app/lib/app/services.dart:79-96` (`final AppUpdater? updater;`, `Platform.isAndroid ? PlayUpdater() : null`)
- Modify: `app/lib/app/app.dart:103-106` (Android: `UpdateGate(updater: s.updater!, child: child!)`)
- Test: every `Services(` constructed in `app/test` gets `updater: null`.

**Interfaces:**
- Consumes: `AppUpdater`, `UpdateGate` from Task 1.
- Produces: `class PlayUpdater implements AppUpdater`.

- [ ] **Step 1:** `flutter pub add in_app_update:^5.0.0`.
- [ ] **Step 2:** `PlayUpdater.available()` = `InAppUpdate.checkForUpdate()` has `updateAvailability ==
  UpdateAvailability.updateAvailable && immediateUpdateAllowed`; `update()` = `performImmediateUpdate() ==
  AppUpdateResult.success`, exceptions → false. Confirm the names against the 5.0.0 API (`read_package_uris`).
- [ ] **Step 3:** wire `services.dart` and `app.dart`; fix `Services(` callers in tests.
- [ ] **Step 4:** `flutter analyze` (whole app) → no new issues; `flutter test test/features/update test/app` → PASS.
- [ ] **Step 5: Commit** `feat(app): check Play for a newer version on Android`.
