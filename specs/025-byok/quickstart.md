# Quickstart: BYOK

1. Server: run the migration with the binary's `migrate` (it also runs at boot).
2. Save a key: `curl -X POST $SERVER/keys -H "authorization: Bearer $SESSION" \
   -H 'content-type: application/json' -d '{"provider":"openai","key":"sk-..."}'`
   Answer: `{"kunci":[...],"rute":{},"penyedia":[...]}`, never the key.
3. Route chat: `curl -X PUT $SERVER/keys/routes -H "authorization: Bearer $SESSION" \
   -H 'content-type: application/json' -d '{"kemampuan":"chat","provider":"openai","model":"gpt-4o-mini"}'`
4. Chat through the proxy as usual (`POST /v1/openrouter/chat/completions`): it now reaches OpenAI with the owner's
   key; `GET /quota` keeps usage still.
5. App: Settings > "Kunci API sendiri"; add, route, delete.
