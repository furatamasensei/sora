# Data model: default assistant overlay

## AssistSession (memory only, phone)
- `jpeg`: bytes, optional (absent = protected screen or screenshot access off)
- `text`: string, ≤ 4,000 chars (visible screen text)
- `url`: string, optional (app's web link, http/https)
- `open`: bool — while true the mic is on for the session and the camera source "layar" is offered
- Dropped entirely when the card closes.

## CardView (Dart → card)
- `state`: "listening" | "thinking" | "speaking" | "error"
- `heard`: string; `reply`: string (grows as it streams); `note`: string (e.g. "Sora belum masuk")
