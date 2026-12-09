# Implementation Plan: Live Camera (`040-live-camera`)

## Architecture
- **Server (`sorarin`)**: `POST /chat` (`Ask`) accepts optional `image` (base64 JPEG, ≤ `MAX_IMAGE` = 1,572,864 bytes) and attaches it as `image_url` in the user message.
- **Transport & Voice (`sora`)**: `ServerChat.send`/`sendSpoken` accepts `Attachment?`, `VoiceLoop.setCameraCapture` registers a frame-capture callback used in `_answer()`, and `Engine` exposes `openCamera`, `setCameraCapture`, and `askTyped`.
- **UI (`sora`)**: `LiveCameraPage` (`/camera`) uses `camera` (`ResolutionPreset.high`, JPEG, audio disabled) with `EdgeGlow`, `VoiceRing`, speech-synced `ReplyText`, flip/flash/keyboard/close controls, and `AppLifecycleListener` release.
- **Entry Points**: Card Mode (`assist_card.dart` -> `sora/card` `openCamera` -> `SoraSession.kt` -> `sora/assist` `openCamera` -> `AssistBridge`), Chat Mode & Voice Mode (`chat_view.dart` `_VoiceRightActions`).

## Constitution Check
- **I–V**: Follows on-demand permissions, immediate camera release in background, plain Indonesian copy, and shared `VoiceLoop` / `ServerChat` contracts.
