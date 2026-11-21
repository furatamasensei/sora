# Phone: play a specific song Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `putar_musik` on the phone plays the requested song instead of stopping at the search page.

**Architecture:** Search YouTube Music's InnerTube endpoint (`youtubei/v1/search`, songs filter), take the most-played
`videoId`, open `https://music.youtube.com/watch?v=<id>` (verified on the test phone: YT Music goes to PLAYING).
On any search failure, fall back to today's search-page link.

**Tech Stack:** Dart `dart:io` HttpClient (as `app/lib/session.dart`), `url_launcher`.

**Spec:** agreed in conversation 2026-11-21 (no separate doc; small change).

## Global Constraints

- No new dependency. Request body: `clientName` `WEB_REMIX`, `params` `EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D` (songs).

## Review Focus

- No network / endpoint change: falls back to the search page, never throws.
- Empty or unexpected JSON: `mostPlayedSongId` returns null.

---

### Task 1: song lookup + play

**Files:** Modify `app/lib/tools.dart`; Test `app/test/tools_music_test.dart`

**Interfaces:** Produces `String? mostPlayedSongId(Map<String, dynamic> searchResponse)`.

- [ ] Write failing test: trimmed InnerTube response → `'BLQPNaBklGA'`; `{}` → null.
- [ ] Run `flutter test test/tools_music_test.dart` → FAIL.
- [ ] Implement `mostPlayedSongId` (highest "N[KMB] plays", `hl: en`; first song on ties) and the HTTP call in `putar_musik`.
- [ ] Run test → PASS; `dart analyze lib/tools.dart`.
- [ ] Build arm64 APK, install with `adb install -r`, ask Sora for a song, confirm `PLAYING` in `dumpsys media_session`.
- [ ] Commit, PR.
