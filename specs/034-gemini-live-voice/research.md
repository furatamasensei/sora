# Research: Gemini Live voice mode

Sources: aistudio.google.com/docs/live-api (get-started-websocket, ephemeral-tokens, tools), aistudio.google.com/docs/pricing,
fetched 2026-12-05.

## Ephemeral token
- Decision: `POST https://generativelanguage.googleapis.com/v1beta/auth_tokens` with `x-goog-api-key`, body
  `{uses: 1, expireTime: now+2m, newSessionExpireTime: now+1m, liveConnectConstraints: {model, config}}`; return
  `token.name`.
- Rationale: locks model, system instruction, voice and tools server-side; the client cannot change them.
- Alternatives: raw key in client (rejected, FR-005); server relay (rejected in design).

## Connection
- Decision: `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained?access_token=<token>`;
  first message `{setup: {model}}` (config comes from the token), then `realtimeInput.audio`
  `{data: base64 PCM16, mimeType: "audio/pcm;rate=16000"}`.
- Server messages: `setupComplete`; `serverContent.modelTurn.parts[].inlineData` (base64 PCM16 24 kHz);
  `serverContent.inputTranscription.text`, `outputTranscription.text`; `serverContent.interrupted`;
  `serverContent.turnComplete`; `toolCall.functionCalls[{id,name,args}]`; `goAway`.
- Client tool answer: `{toolResponse: {functionResponses: [{id, name, response: {result}}]}}`.

## Model
- Decision: `gemini-4-live` (pricing page lists a free tier); config `responseModalities: ["AUDIO"]`,
  `inputAudioTranscription: {}`, `outputAudioTranscription: {}`, `speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName`
  (a female voice, builder checks the voice list), `systemInstruction`, `tools: [{functionDeclarations}]`.
- Alternatives: `gemini-3.8-live` (same price, older).

## Tools conversion
- Decision: map each `agent::tools()` entry `{type:function, function:{name, description, parameters}}` to
  `{name, description, parameters}`; JSON-schema subset used there (object/string/integer, required) is accepted.

## Rust websocket
- Decision: `tungstenite` 0.30 (already in host) with `rustls-tls-webpki-roots`, sync, on a dedicated thread per
  session; reader/writer split by setting a short read timeout on the stream and polling an mpsc for outgoing frames.
- Rationale: hub and host are thread-based (no tokio in the voice path); rustls keeps openssl out of Android.
- Check: `cargo tree -i openssl-sys --target aarch64-linux-android` (in app/native/hub) stays empty.

## Web audio
- Decision: `getUserMedia({audio: {echoCancellation: true, noiseSuppression: true}})` → AudioWorklet that downsamples
  to 16 kHz PCM16 and posts 100 ms frames; playback via an AudioContext at 24 kHz scheduling AudioBufferSources back to
  back; `interrupted` stops every scheduled source.
- `_headers` Permissions-Policy must allow `microphone=(self)`.
