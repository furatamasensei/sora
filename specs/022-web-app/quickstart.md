# Quickstart: Sora on the web

```powershell
cd app
flutter pub get
flutter gen-l10n
flutter run -d chrome -t lib/main_web.dart --dart-define=SORARIN_SERVER=http://127.0.0.1:8080
```

Run the server locally (Sorarin worktree) with `WEB_ORIGINS=http://localhost:*` so the page's requests are accepted,
and Google's web client must list the same origin.

Release build and deploy: `app/tools/deploy_web.ps1`, or the two commands in `docs/web-app.md`.