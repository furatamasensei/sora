# Note folders

## Intent

Users organise their notes (`catatan`) into folders, nested to any depth. Moving things around is direct
manipulation on the grid itself, like a phone's home screen, and every change animates.

## Goals

- Folders nested to any depth; a note or folder sits in at most one folder.
- Folders show as cards in the notes grid, before the notes. Tapping one opens it; a breadcrumb row above the grid
  shows the path (`Catatan › Kerja › Proyek`) and each crumb goes back to that level (system back goes up one).
- Long press on a card opens a context menu. If the finger moves while held, the menu closes and the card is
  dragged instead.
- Drag a note onto another note: a new folder holding both is made in the current folder, and its name is asked
  for (default `Folder baru`).
- Drag a note or folder onto a folder card: it moves inside. Onto a breadcrumb crumb: it moves to that level.
- A folder cannot be dropped into itself or its own descendants (the target does not light up).
- Context menu. Note: Buka, Sematkan/Lepas sematan, Pindahkan ke… (folder picker), Hapus. Folder: Ganti nama,
  Pindahkan ke…, Hapus.
- Deleting a folder moves its contents to its parent (no notes are lost).
- A new note is made in the folder being viewed. The editor app bar gets a folder button (next to pin) that
  opens the same folder picker.
- Fully animated: the dragged card lifts (scale + shadow) and follows the finger; a target card grows and tints
  when hovered; cards re-flow with animated position changes when items move, appear or disappear; opening a
  folder slides/fades to its level.

## Non-goals

- Sharing folders, folder colours/icons, sorting options.
- Reordering by hand: the order stays pinned first, then newest.
- Sora (voice) creating or moving folders. Sora keeps working on notes and ignores folders.

## Data (one atomic map, existing sync)

Folders live in the same `/memos` map as notes, so the existing optimistic save, cache and merge-by-id work
unchanged.

- Note: `{title?, body, pinned?, updated, in?}`. `in` = parent folder id; absent = top level.
- Folder: `{folder: true, title, updated, in?}` (no body). Ids use the same `n<ms>` scheme as notes.
- An `in` that names a missing folder (deleted on another device) shows the item at top level.
- Server `memos_put` validation accepts `in` (string id) and `folder` (bool); `body` is required unless
  `folder` is true.
- `core/src/memos.rs` (Sora's `catatan` tool): list, search and title lookup skip folder entries; updates keep
  the `in` they read.

## App

- `Memo` gains `folder` (bool) and `inFolder` (`in`), round-tripped in `fromJson`/`toJson`/`copyWith`/`props`.
- The editor keeps `in` on save (today it rebuilds `Memo(title, body, pinned)` and would drop it) and receives
  the folder to create in.
- `NotesState` derives children of a folder (folders first, then pinned, then newest) and the path to a folder.
- `NotesCubit` gains: `createFolder(name, parent, members)`, `rename`, `move(ids, folder)`, `deleteFolder`
  (re-parents children). Multi-item changes go in one `PUT` with the existing optimistic rollback.
- The current folder is page state (`NotesCubit` field), not a route, so the shared editor cubit keeps working.

## Calls made in review (builder's, open to correction)

- Old clients: every device of this account is updated together, so no compatibility layer. Deploy order:
  server, then core (glasses/desktop), then app.
- Moving, re-parenting and renaming do not change `updated`, so order stays by last edit and a moved note keeps
  its place; deleting a folder does not push its children to the top.
- Desktop (mouse): right-click opens the same context menu; dragging uses the same long-press-then-move path.

## Approaches considered

1. **Folders as entries in the memos map (picked).** One store, atomic saves, sync and cache for free; needs a
   small server validation change and Sora must skip folder entries.
2. A separate `/memo-folders` blob: keeps memo shape untouched, but adds a route, a second fetch/cache, and
   non-atomic moves across two stores.
3. Path strings on notes (`"Kerja/Proyek"`): no folder entities, but empty folders cannot exist and renames
   rewrite every note.

## Left to the builder

- Drag mechanics (Flutter `LongPressDraggable`/`DragTarget` or a custom gesture), exact durations and curves,
  how the masonry columns animate re-flow, the folder card's look (an icon plus name and item count in the
  existing card style), and the folder picker's widget.
