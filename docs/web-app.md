# Sora on the web

The same app, built for a browser tab: chatting, agenda, to-do, notes, money, settings and subscriptions. No voice,
no wake word, no glasses and no devices — a tab has none of that, so those screens are not shown and the engine
reports no capabilities.

## What runs where

| Piece | Where |
| --- | --- |
| UI, chat page, every page | the Flutter app (`app/lib`), built with `lib/main_web.dart` |
| Sora's brain | the server: `POST /chat` (Sorarin `server/src/http/handlers/chat.rs`), streamed back as the app's chat events |
| Tools (agenda, to-do, notes, money) | the server, through the shared agent (`server/src/services/agent.rs`) |
| Session, data, payments | the same Sorarin API the phone uses |

The browser never holds a provider key: the server runs the turn with its own key and meters it against the
account's subscription, exactly as it does for a scheduled automation.

## Build and deploy

```powershell
cd app
flutter pub get
flutter gen-l10n
flutter build web --release -t lib/main_web.dart -o build/web
# then, with the cf CLI logged in:
wrangler pages deploy build/web --project-name sora-web --branch main
```

`app/tools/deploy_web.ps1` does the same two steps. `web/_headers` and `web/_redirects` ship with the build and set
the security headers Pages serves (no microphone, no geolocation) and the single-page fallback for deep links.

## Configuration

- **Server origin(s)**: the server only answers a browser that is on its allow list (`WEB_ORIGINS` on Sorarin,
  comma-separated). Add the Pages domain, and `http://localhost:8080`-style origins for local work.
- **Google sign-in**: the Web OAuth client (`webClientId` in `lib/core/config.dart`) must list the Pages domain under
  *Authorized JavaScript origins* in the Google Cloud project, or the popup is refused.
- **Local run**: `flutter run -d chrome -t lib/main_web.dart --dart-define=SORARIN_SERVER=http://127.0.0.1:8080`.

## Boundaries kept by the build

`lib/core/platform.dart`, `services_platform.dart`, `chat_transport_platform.dart`,
`google_auth_platform.dart`, `pinning_platform.dart` and `notes/data/note_images.dart` pick a file per platform with
conditional exports, so `dart:io`, rinf and the native plugins are never reached from `main_web.dart`.