# Contract: `POST /chat` with device tools (additive)

Server: `../sorarin/server/src/http/handlers/chat.rs`. Today's body `{text, history?, tz?}` and its SSE events
(`start`, `activity`, `part`, `done`, `failed`) stay as they are; old clients keep working.

## Request (new optional fields)

```json
{
  "text": "pasang alarm jam 6",
  "history": [{"role": "user", "content": "..."}, {"role": "assistant", "content": "..."}],
  "tz": 420,
  "device_tools": ["pasang_alarm", "telepon", "kirim_pesan", "putar_musik", "navigasi", "lokasi",
                   "lihat_kamera", "ambil_foto", "lihat_layar", "browser"],
  "resume": {
    "call": {"id": "call_1", "name": "pasang_alarm", "args": {"jam": "06:00"}},
    "result": {"text": "alarm dipasang 06:00"}
  }
}
```

- `device_tools`: names only. Schemas live on the server (one copy). Unknown names are ignored. Missing or empty →
  no device tool is offered (web and old builds).
- `resume`: present only on the request that answers a `device_call`. The server rebuilds
  `system, history, user(text), assistant(tool_call=call), tool(result)` and continues the loop. `call.name` must be
  in `device_tools`, else `400 invalid_chat`.
- `result` is `{"text": "..."}` or `{"text": "...", "image": "<base64 jpeg>"}` (camera/screen). Image ≤ 1.5 MB
  after base64, else `400 invalid_chat`. `text` ≤ 6000 chars (cut like other tool output).

## Response events (SSE `data:` frames; new kind)

```json
{"kind": "device_call", "id": 1, "call": {"id": "call_1", "name": "pasang_alarm", "args": {"jam": "06:00"}}}
```

- Last event of the turn. The server keeps no turn state and no connection.
- The app runs the tool and posts the same `text` + `history` + `device_tools` with `resume`.
- If the app does not answer (closed, offline), nothing happens; the next question starts a new turn.
- The `activity` event before it carries the app's own word for the tool (`activity.alarm`, ...), as today.

## Other tools

All `core/src/tools.rs` + `integrations.rs` + `connectors.rs` server-runnable tools move into
`services/agent.rs::tools()`/`tool()`, with their activity words in `handlers/chat.rs::activity`.
Rich answers (plan cards, files) keep the event kinds the app's `ChatEvent` parser already reads
(`app/lib/features/chat/data/chat_event.dart`).
