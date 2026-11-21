# To-do task detail page

**Intent:** each task gets a clean, Notion-like page to read everything about it; the list stays quick.

**Agreed in chat (user's calls):**
- Tap a task (top-level or subtask) → its detail page. Tap the progress ring of a task with subtasks → fold/unfold
  (replaces tap-to-fold). Long press stays as it is (leaf: edit in place; with subtasks: actions sheet).
- Detail page is a read view; actions are icon buttons in the app bar, not a bottom sheet.

**Approaches:** chevron for folding (rejected by the user: the ring already means "subtasks"); tap-to-fold kept with
detail behind a menu (hides the main feature).

**Design (my calls):**
- Route `/todo/task` (go_router, `extra`), like `/notes/edit`: the card's `TodoListCubit`, the task's path, tag
  colours and the card's action callbacks, so one implementation of due/tags/attach/remove serves both.
- Body: check box + title (struck when done), creator/due/tag chips, attachments (tap opens, long press removes),
  subtasks (check box, tap opens their page) and the "Subtask…" add row for top-level tasks.
- App bar: edit (rename dialog), due, tag, attachment, delete. The page follows the cubit; when the task is gone it
  closes.
- Ring hit area grows left and vertically only (48 px tall), so the ring stays aligned with the list card's ring.
