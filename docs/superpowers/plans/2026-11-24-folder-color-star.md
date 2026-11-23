# Folder colour and star Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** colour and star folders. **Spec:** `docs/superpowers/specs/2026-11-24-folder-color-star-design.md`

## Global Constraints
- Copy: `Warna…`, `Bawaan`, `Bintangi`, `Lepas bintang`. Colours from `tagPalette`. `updated` unchanged.

## Review Focus
- An unknown colour string shows the default look (no crash): `tagColor` gives grey; a folder card treats a null colour as default. Test in Task 3.

### Task 1: server accepts `color`
- [ ] Extend `memos_accept_folders`: `{"folder": true, "title": "K", "color": "#E57373"}` → 200; `"color": 3` → 400. Then allow `color` (string) in `memo_ok`. `cargo test -p sorarin-server memos` passes; commit.

### Task 2: `Memo.color`, cubit `setColor` / `star`, starred folders first
- [ ] Tests: `color` round-trips and is dropped when null; `copyWith(color: () => null)` clears; `children` puts pinned folders first then by name; `setColor('k', '#E57373')` and `star('k', true)` save one entry each with `updated` unchanged.
- [ ] `Memo({String? color})`, `copyWith(String? Function()? color)`; `NotesCubit.setColor(String id, String? color)`, `star(String id, bool on)` via `_change`. `flutter test test/features/notes` passes; commit.

### Task 3: menu, colour sheet, card look
- [ ] Page tests: hold `Kerja` → `Bintangi` → star icon on the card (tooltip-free: `find.byIcon(TablerIcons.starFilled)`); hold → `Warna…` → tap the first swatch → `saveAll` has `color: '#E57373'`.
- [ ] `FolderCard(color: Color?, starred: bool)`; `pickColor(BuildContext, String? current) -> Future<(String?,)?>` in `widgets/folder_picker.dart`. Hot reload, analyze clean; commit.
