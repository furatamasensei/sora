# Contract: `POST /chat` with device tools (additive)

Server: `../sorarin/server/src/http/handlers/chat.rs`. Today's body `{text, history?, tz?}` and its SSE events
(`start`, `activity`, `part`, `done`, `failed`) stay as they are; old clients keep working.

## Request (new optional fields)

```json
{
  "text": "pasang alarm jam 6",
  "history": [{"role": "user", "content": "..."}, {"role": "assistant", "content": "..."}],
  "tz": 420,
  "device_tools": [{"type": "function", "function": {"name": "pasang_alarm", "description": "...",
                    "parameters": {"type": "object", "properties": {"jam": {"type": "string"}}}}}],
  "resume": {
    "call": {"id": "call_1", "name": "pasang_alarm", "args": {"jam": "06:00"}},
    "result": {"text": "alarm dipasang 06:00"}
  }
}
```

- `device_tools`: OpenAI function specs of the tools this device runs. Their one copy is the app's own tool code
  (`PhoneTools.specs`, desktop tools), so device code stays on the device. Limits: ≤ 24 tools, ≤ 24 KB JSON
  total, names `^[a-z_]{1,40}$`, a name equal to a server tool → `400 invalid_chat`. Missing or empty → no device tool
  (web and old builds).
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
