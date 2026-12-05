# Web voice mode through Gemini Live (trial)

## Intent

The browser build has no voice mode (`chat_view.dart` returns early on web). The owner wants to try Gemini Live's
full speech-to-speech experience there, on the free tier, as a comparison against the current voice pipeline
(STT → chat → TTS), mainly to see whether it mishears less.

## Goals

- Tapping the mic in the web composer starts voice mode: the page listens, Gemini Live answers in speech as Sora.
- Sora's persona carries over: the same chat system prompt (`system_prompt_chat`: about, style, facts, local time).
- The Gemini key never reaches the browser: the server mints a short-lived Live token from the owner's BYOK key.
- Ending voice mode (stop button, Back, leaving the page) closes the session and the mic.
- Full mode: voice has the same tools as web text chat (`agent::tools()`: agenda, todo, notes, finance reads; add todo,
  add note), run on the server exactly as `/chat` runs them.

## Non-goals

- Tools web text chat lacks (hub-side tools, MCP connectors): voice gets what `/chat` has, nothing more.
- Phone and desktop: the same token endpoint serves them later through the Rust hub; not in this trial.
- Paid tier, usage caps, OpenRouter routing.

## Anti-goals

- The page holding the raw Gemini key.
- Audio passing through the server.

## Constraints

- Free tier: Google may use free-tier data to improve its products; rate limits apply. A key on a project with
  billing linked is billed (paid tier).
- Gemini Live is a WebSocket API; ephemeral tokens are created with the key and are single-use and short-lived.

## Approaches

1. **Direct (picked)**: server `POST /voice/live-token` mints an ephemeral token (model, system prompt, voice locked in
   the token's constraints) from the user's BYOK Gemini key; the page opens the Live WebSocket itself, streams mic PCM
   16 kHz up and plays the 24 kHz PCM it gets back. Audio never touches the server.
2. Server relay over `wss`: the server holds the Live session and forwards audio. More server load and bandwidth, no
   gain for a trial.

## Design

- **Server (sorarin)**: `POST /voice/live-token` (signed in). Reads the user's Gemini key (`byok`), builds the chat
  system prompt, calls Gemini's auth-token endpoint with `uses: 1`, a few minutes' expiry and the Live constraints,
  and the tool declarations (`agent::tools()` converted to Gemini `functionDeclarations`), returns `{token, model}`.
  `POST /voice/tool {name, args, tz}` (signed in) runs one call through `agent::tool` and returns its text. No key saved → 409 with a reason the app shows ("add a Gemini key").
- **App (web)**: `WebEngine` gains the voice path: fetch the token, open the Live socket, capture the mic with
  `getUserMedia` + an AudioWorklet (PCM16 16 kHz), play replies through Web Audio, publish `listen` / `micLevel` /
  `speakLevel` in `SoraView` so the existing orb and voice UI draw it. `chat_view.dart` drops the `isWeb` early return
  for voice. A Live `toolCall` is posted to `/voice/tool` and its result sent back as `toolResponse`; the orb shows the
  activity meanwhile. Heard and spoken transcripts (Live's input/output transcription) land in the chat as user/Sora turns.

## Left to the builder

- Exact Live model id and voice name (newest free-tier native-audio model at build time, checked in the docs).
- Interruption handling details (Live's server VAD; stop playback on `interrupted`).
