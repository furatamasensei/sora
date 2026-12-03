# Quickstart: Search and Notifications

## Run it

```powershell
cd C:/Users/donny/dev/wt/sora-search-notifications/app
flutter pub get
flutter gen-l10n
flutter analyze lib/features/search lib/features/reminders
flutter test test/features/search test/features/reminders
```

## Try it on the phone

1. Open the drawer: the magnifier and the bell sit right of Sora's name.
2. Tap the magnifier, type a word that is in a note and in a task: both groups show at once, last group is
   conversations once they load.
3. Tap a task result: its list opens with the task on screen.
4. Go back, tap the bell: late, today, upcoming. Go back, open the drawer: the count is gone.
5. Add a task due a minute from now and leave the phone: one notification, with the task's text.

## Where it lives

- Matcher and grouping: `lib/features/search/data/search_index.dart`
- Reminders: `lib/features/reminders/data/reminder.dart`
- To-do notifications: `lib/features/reminders/data/todo_reminders.dart` (scheduled from `TodoRepository`)
