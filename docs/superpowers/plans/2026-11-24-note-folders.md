# Note folders Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Nested note folders with drag-to-merge/move, context menu, breadcrumb navigation, all animated.

**Architecture:** Folders are entries `{folder:true, title, updated, in?}` in the existing `/memos` map; notes gain
`in`. Server validation and Sora's tool learn the two keys. The app derives the tree in `NotesState`, changes it
through `NotesCubit` (multi-entry changes in one PUT), and renders it on the notes page.

**Tech Stack:** Rust (axum server, core), Flutter (flutter_bloc, material_ui).

**Spec:** `docs/superpowers/specs/2026-11-24-note-folders-design.md`

## Global Constraints

- UI copy in Indonesian: `Folder baru`, `Ganti nama`, `Pindahkan ke…`, `Hapus`, `Buka`, `Sematkan`/`Lepas sematan`.
- `updated` changes only on note edits, never on move/rename/re-parent.
- No new dependencies.

## Review Focus

- A folder dropped on itself or a descendant: refused (no target highlight, `move` is a no-op). Test in Task 4.
- An `in` naming a missing folder: the item shows at top level. Test in Task 4.
- Deleting a folder with sub-folders: direct children move to the parent, grandchildren stay inside. Test in Task 4.
- The editor saving a note inside a folder keeps `in`. Test in Task 3 (`copyWith` keeps it) and Task 5.
- Sora `list`/`search`/`show by title` never returns a folder. Test in Task 2.

---

### Task 1: Server accepts `in` and `folder`

**Files:** Modify `server/src/settings.rs` (`memos_put`), test in `server/src/main.rs`.

- [ ] Test `memos_accept_folders`: PUT `{"f1": {"folder": true, "title": "Kerja", "updated": 1}, "m1": {"body": "x", "in": "f1"}}` → 200 and GET returns both; `{"m2": {"title": "no body"}}` → 400; `{"m3": {"body": "x", "in": 5}}` → 400.
- [ ] `memo_ok`: allow keys `in` (string) and `folder` (bool); `body` required unless `folder == true`.
- [ ] `cargo test -p server memos` passes; commit.

### Task 2: Sora's `catatan` skips folders

**Files:** Modify `core/src/memos.rs`.

- [ ] Test: a map with a folder entry titled `Kerja` and a note → `list` has only the note, `search "kerja"` finds no folder, `show` with id `Kerja` errors.
- [ ] Filter `m["folder"] == true` out in `ordered` and `resolve`. `append/update/pin` already clone the stored map, so `in` is kept.
- [ ] `cargo test -p core memos` passes; commit.

### Task 3: `Memo` carries `folder` and `inFolder`

**Files:** Modify `app/lib/features/notes/data/memo.dart`; test `app/test/features/notes/memo_test.dart`.

**Produces:** `Memo({..., bool folder = false, String? inFolder})`; `copyWith(..., bool? folder, String? Function()? inFolder)`
(a function so it can be cleared to null).

- [ ] Test round-trip: `fromJson({'folder': true, 'title': 'K', 'in': 'f0', 'updated': 3}).toJson()` equals the input; a note without `in` writes no `in` key; folder JSON writes no `body`; `copyWith(title: 'x')` keeps `inFolder`.
- [ ] Implement; include both in `props`.
- [ ] `flutter test test/features/notes/memo_test.dart` passes; commit.

### Task 4: Tree state and folder operations

**Files:** Modify `notes_cubit.dart`, `notes_repository.dart`; test `notes_cubit_test.dart`.

**Produces:**
- `NotesRepository.saveAll(Map<String, Memo?> changes) -> Future<bool>` (one PUT; `save` calls it).
- `NotesState.folder` (`String?`, current folder), `children(String? folder) -> List<MapEntry<String, Memo>>`
  (folders first by title, then pinned, then newest; an item whose `in` is missing counts as top level),
  `path(String? folder) -> List<MapEntry<String, Memo>>` (root→folder), `canMove(String id, String? into) -> bool`.
- `NotesCubit.open(String? folder)`, `createFolder(String name, List<String> members) -> Future<String>` (in the
  current folder), `rename(String id, String name)`, `move(List<String> ids, String? into)`, `deleteFolder(String id)`.

- [ ] Tests: `children` order and orphan rule; `createFolder('Ide', ['a','b'])` puts both inside a new folder in the current folder in one `saveAll`; `move(['f1'], 'f2')` where `f2` is inside `f1` changes nothing; `deleteFolder` moves direct children to the parent; `updated` unchanged by move/rename; failed save rolls back.
- [ ] Implement.
- [ ] `flutter test test/features/notes` passes; commit.

### Task 5: Editor keeps the folder and can move a note

**Files:** Modify `note_editor_page.dart`, `notes_page.dart` (`_open` passes the current folder); create
`widgets/folder_picker.dart`.

**Produces:** `Future<(String?,)?> pickFolder(BuildContext, NotesState, {String? moving})` — a bottom sheet of the
tree (indented), `Catatan` as root; returns `null` when dismissed, `(id,)` on pick; hides `moving` and its subtree.

- [ ] Editor saves `(_old ?? Memo(inFolder: folder)).copyWith(title, body, pinned)` style so `in` survives; folder button next to pin opens `pickFolder` and sets the target.
- [ ] Widget test: saving a note opened inside `f1` keeps `in: f1`.
- [ ] Hot reload, analyze clean; commit.

### Task 6: Grid with folders, breadcrumb, menu, drag and animation

**Files:** Modify `notes_page.dart`; create `widgets/folder_card.dart`, `widgets/note_drag.dart`.

- [ ] Folder card: folder icon, name, item count, existing card style.
- [ ] Breadcrumb row (`Catatan › …`), each crumb a drop target; `PopScope` goes up one level; level change uses `AnimatedSwitcher` (fade + slide).
- [ ] Long press opens the context menu at the card; moving past drag slop closes it and starts a drag (`LongPressDraggable` feedback scaled 1.05 with elevation). Right-click opens the menu.
- [ ] Drop on note → `createFolder` then rename dialog prefilled `Folder baru`; on folder/crumb → `move`. Targets scale + tint while hovered and only accept when `canMove`.
- [ ] Re-flow: cards keyed by id animate position (implicit animation on layout change) and fade/scale in and out.
- [ ] Hot reload, analyze clean; commit.
