# Data Model: Search and Notifications

Nothing new is stored on the server. Two small local types carry the results, and one preference remembers what was
read.

## SearchHit (in memory)

| Field | Meaning |
| --- | --- |
| `kind` | conversation, agenda, todo, note, finance |
| `title`, `subtitle` | the row's two lines (the subtitle may be empty) |
| `at` | when it happened: updated, start, due, day |
| `conversationId` / `eventId` / `list` + `path` / `noteId` | how to open it |
| `path` | a task's text, then its subtask's text |

Built by `searchAll(query, sessions, events, todoLists, memos, finance)`, grouped in the order agenda, to-do, notes,
money, conversations. Matching folds case and the accents of Latin letters one character for one, so a highlight's
indices are the text's own.

## Reminder (in memory)

| Field | Meaning |
| --- | --- |
| `id` | stable: `a:<event>:<start ms>`, `t:<list>:<path>:<due text>`, `d:<debt>:<due>` |
| `kind` | agenda, todo, debt |
| `title`, `subtitle` | the item, then its place/note/list |
| `at` | when it is due |
| `overdue` | already late (drives the group and the red icon) |
| `list`, `path`, `eventId` | how to open it |

`buildReminders(now, events, todoLists, debts)` keeps: agenda events starting within 24 h (or already going), to-dos
due today or before and not done (subtasks included), debts due in three days or before and not settled. Sorted late
first (oldest first), then today, then upcoming.

## Preferences

| Key | Shape | Meaning |
| --- | --- | --- |
| `reminders_seen` | JSON list of strings | the reminder ids already read; rewritten with only the ids still in the list each time the page opens |

## Phone notifications (Android)

`planTodoReminders(lists, now)` → one per open task with a due date today or later: at its time, or 08:00 on its day
when it has none; a minute from now when that time already passed today. Notification id: 31-bit hash of list + path,
high bit set so it never meets a debt reminder's id. Payload `todo-item` marks this app's to-do reminders when the
pending ones are replaced.
