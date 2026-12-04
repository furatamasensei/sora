# Data Model: BYOK

## Tables (server)

```sql
CREATE TABLE IF NOT EXISTS api_keys (
    sub        text NOT NULL,
    provider   text NOT NULL,
    secret     bytea NOT NULL,     -- accounts::seal(settings_key, key)
    last4      text NOT NULL,
    status     text NOT NULL,      -- "ok" once the provider accepted it
    updated_at bigint NOT NULL,
    PRIMARY KEY (sub, provider)
);

CREATE TABLE IF NOT EXISTS api_key_routes (
    sub        text NOT NULL,
    capability text NOT NULL,      -- chat | stt | tts
    provider   text NOT NULL,
    model      text NOT NULL DEFAULT '',
    updated_at bigint NOT NULL,
    PRIMARY KEY (sub, capability)
);

CREATE TABLE IF NOT EXISTS byok_usage (
    sub   text NOT NULL,
    day   text NOT NULL,           -- WIB day, like daily_usage
    calls bigint NOT NULL DEFAULT 0,
    usd   double precision NOT NULL DEFAULT 0,
    PRIMARY KEY (sub, day)
);
```

Deleting a key deletes its routes (done in the handler, one transaction-free pair of queries: delete key, delete
routes where provider = key.provider).

## Provider catalog

| id | style | base | chat | models | capabilities |
| --- | --- | --- | --- | --- | --- |
| openrouter | OpenAI | https://openrouter.ai/api/v1 | chat/completions | models | chat, stt, tts |
| openai | OpenAI | https://api.openai.com/v1 | chat/completions | models | chat, stt, tts |
| anthropic | Anthropic | https://api.anthropic.com/v1 | messages | models | chat |
| gemini | Gemini | https://generativelanguage.googleapis.com/v1beta | models/{model}:generateContent | models | chat |
| groq | OpenAI | https://api.groq.com/openai/v1 | chat/completions | models | chat, stt |
| deepseek | OpenAI | https://api.deepseek.com/v1 | chat/completions | models | chat |
| mistral | OpenAI | https://api.mistral.ai/v1 | chat/completions | models | chat, stt |
| xai | OpenAI | https://api.x.ai/v1 | chat/completions | models | chat |

Auth: `Authorization: Bearer` for OpenAI-compatible, `x-api-key` + `anthropic-version: 2023-06-01` for Anthropic,
`x-goog-api-key` for Gemini.

Default models (used only when neither the route nor the request names one): openrouter `openai/gpt-4o-mini`,
openai `gpt-4o-mini`, anthropic `claude-3-5-haiku-latest`, gemini `gemini-2.0-flash`, groq
`llama-3.3-70b-versatile`, deepseek `deepseek-chat`, mistral `mistral-small-latest`, xai `grok-2-latest`.

## HTTP contract (app)

`GET /keys` →
```json
{
  "kunci": [{"provider":"openai","nama":"OpenAI","akhir":"9f3a","status":"ok"}],
  "rute": {"chat": {"provider":"openai","model":"gpt-4o-mini"}},
  "penyedia": [{"id":"openai","nama":"OpenAI","kemampuan":["chat","stt","tts"]}]
}
```

`POST /keys` `{"provider":"openai","key":"sk-..."}` → the same snapshot, or `400 invalid_api_key` /
`400 unknown_provider` / `502 provider_unreachable`.

`DELETE /keys/{provider}` → the same snapshot.

`PUT /keys/routes` `{"kemampuan":"chat","provider":"openai","model":"gpt-4o-mini"}` → the same snapshot;
`provider: null` (or absent) clears the capability; refused with `400 invalid_capability` / `400 no_key`.

`GET /keys/{provider}/models` → `{"model":["gpt-4o-mini",...]}` (cached one hour per provider+key fingerprint).

## Proxy rule

`capability(provider, path, body)`:

- `path == "audio/transcriptions"` → `stt`.
- `provider == "openrouter" && path == "chat/completions"` → `tts` when the body's `modalities` includes `audio`,
  else `chat`.
- anything else → none (tavily and unknown calls never use BYOK).

`route(sub, capability)` → (provider, key, model) when the account has both rows and the secret opens; else none.
