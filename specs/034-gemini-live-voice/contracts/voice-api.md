# Contract: Sorarin voice routes

Both routes require a signed-in session (`Authorization: Bearer <session>`), like `/chat`.

## POST /voice/live
Request: `{"tz": <minutes east of UTC>}`
200: `{"token": "auth_tokens/…", "model": "models/gemini-4-live", "expires": "<RFC3339>"}`
503: `{"error": "voice_unavailable", "message": "…"}` — no `GEMINI_API_KEY`, or Google refused the token.
429: throttled (6/minute per user).

## POST /voice/tool
Request: `{"name": "<one of agent::tools() names>", "args": {…}, "tz": <minutes>}`
200: `{"result": "<tool text, ERROR: … on failure>"}`
422: `{"error": "invalid_tool"}` — unknown name or args not an object.
429: throttled (30/minute per user).
