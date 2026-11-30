# Research: default assistant overlay

## Becoming selectable
- **Decision**: `VoiceInteractionService` declared with `BIND_VOICE_INTERACTION` and `android.service.voice` meta-data
  (`sessionService`, `recognitionService`, `supportsAssist="true"`), plus a stub `RecognitionService`.
- **Rationale**: the system lists an app under Default apps → Digital assistant only with a voice interaction service
  and a recognition service. `ROLE_ASSISTANT` is not requestable by apps, so the settings row opens
  `Settings.ACTION_VOICE_INPUT_SETTINGS` (fallback `ACTION_MANAGE_DEFAULT_APPS_SETTINGS`) and reads
  `RoleManager.isRoleHeld(ROLE_ASSISTANT)` for its state.
- **Sources**: developer.android.com/training/articles/assistant, VoiceInteractionSession reference, AOSP roles.

## Screen data
- **Decision**: `setDisableShowContext` not used; `onHandleScreenshot(Bitmap?)` → JPEG (quality 80, long side
  ≤ 1280); `onHandleAssist(AssistState)` → walk `AssistStructure` window nodes collecting `text`/`contentDescription`
  of visible nodes (cap 4,000 chars); `AssistContent.webUri` → link.
- **Rationale**: same data Google's assistant gets; null screenshot = protected screen (FR-009).

## Card window
- **Decision**: `onCreateContentView()` returns a native view anchored to the bottom (ring dot, status, heard, reply,
  close); the session window is the system's assistant window, so no overlay permission.
- **Alternatives**: second Flutter engine (rejected, see plan Complexity Tracking).

## Reaching the brain
- **Decision**: `MainActivity` publishes its `FlutterEngine` in a companion field; the session talks over the
  `sora/assist` channel on it. No engine (Sora closed): the session opens Sora with `startAssistantActivity` (the full
  app; the overlay comes next time) — simpler and allowed for assistants despite background-start limits.
- **Rationale**: one brain (FR-011); background activity starts are blocked except through the assistant session.

## Mic during a session
- **Decision**: new atomic `ASSIST` in the hub: `on = (FRONT || ASSIST) && (EAR || ASSIST || enroll)`; on session start
  `listen = Awake` immediately; on close `ASSIST = false`.
- **Rationale**: FR-004, FR-012 with the smallest change to the existing gate.

## Page reading
- **Decision**: core tool `baca_halaman {url}`: GET with the app's UA, follow redirects, HTML → text (drop
  script/style/nav, collapse whitespace), cap 12,000 chars; http/https only.
- **Alternatives**: Tavily extract (paid per call; not needed for a public page).
