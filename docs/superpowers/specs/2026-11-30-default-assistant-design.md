# Sora as the phone's default assistant (overlay)

## Why
Users mostly use the phone. A wake word without a permanent mic icon is impossible for a third-party app
(hotword detection is system/OEM-only), and an always-open mic switches "Ok Google" off. Android lets the user pick a
default digital assistant: Sora then opens with the assistant gesture (hold power/home, corner swipe), over whatever
app is on screen, and receives that screen (screenshot, text, the app's link). "Ini apa?" while looking at a duck
photo gets an answer about the duck.

## Goals
1. Selectable as the default digital assistant; opened by the system gesture.
2. An overlay at the bottom over the current app (option A): the app stays visible.
3. Reads the screen: screenshot for vision, the screen's text, and the app's link (AssistContent web URI).
4. Turns what is on screen into actions with the existing tools (keuangan, navigasi, kalender, daftar).
5. No "display over other apps" permission needed for it; "Ok Google" no longer conflicts (Sora is the assistant).

## Non-goals
- A wake word without the mic icon (not possible for third-party apps).
- Changing "hai Sora" inside the open app: it keeps working as today.
- Replacing the full Sora screen.

## Anti-goals
- A second copy of Sora's brain (two agents answering).
- Sending the screen anywhere when the user did not invoke Sora.

## Approaches (picked: 1)
1. **Native overlay, existing brain.** `VoiceInteractionService` + session; the session window shows a small native
   (Kotlin) card: Sora's ring, status, live transcript, reply. The running Flutter engine + Rust hub do the work; the
   session hands them the screen and they push the view back over a method channel.
2. Flutter overlay in a second engine (FlutterEngineGroup): the overlay looks like the app, but rinf's Rust hub talks to
   one Dart isolate only, so everything would need a relay through Kotlin. Much larger.
3. Open the full Sora app (option B): smallest, but the user leaves the app they were looking at. Not chosen.

## Design
- **Android:** `SoraAssistService` (VoiceInteractionService), `SoraSessionService`, `SoraSession`, a stub
  `RecognitionService` (required for the assistant to be selectable), `res/xml/assist_service.xml`. The session enables
  `SHOW_WITH_SCREENSHOT | SHOW_WITH_ASSIST`; `onHandleScreenshot` keeps a JPEG; `onHandleAssist(AssistState)` walks the
  `AssistStructure` for visible text and reads `AssistContent.webUri`.
- **Bridge:** the session sends `assist_start {jpeg, text, url}` to the Flutter engine (method channel `sora/assist`);
  Dart forwards it to Rust (`PhoneCommand::Assist`). Rust opens the mic for this session even when the app is not in
  front or the glasses are the brain, and starts listening at once (no wake word). Dart sends the view (status,
  heard, reply) back; the session card shows it. Closing the card ends the session's mic.
- **Screen as context:** the phone host offers the camera source "layar" while a session has a screenshot, so core's
  existing `lihat_layar` tool sees it; the screen text and link go into the turn as context; a new core tool
  `baca_halaman` reads the linked page's text (plain GET, HTML stripped, size-capped).
- **No engine running** (Sora closed): the session opens the full Sora app (`startAssistantActivity`, the only
  activity start Android allows from the background here); the overlay works from the next gesture. Signed out: the
  card says so with a button to open Sora.
- **Setup:** Settings and onboarding get "Jadikan Sora asisten default" (opens the system's default-assistant page);
  the row shows whether Sora holds the role.

## Edge cases
- Screens with `FLAG_SECURE` (banking, etc.): no screenshot; Sora says it can't see that screen.
- The user's "Assist" toggles for screenshot/text are off: Sora works without screen context and says so when asked.
- Glasses connected: during a session the phone listens; the glasses' own listening is project 3.

## Left to the builder
Card visuals within the app's theme colours, the session's mic hand-over timing, text extraction depth/limits,
`baca_halaman` size limit.
