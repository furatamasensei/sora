# Contract: device tools on `/chat`

Unchanged shape (`device_tools` in the request body as OpenAI function specs; `device_call` event; `resume` with the call and its result). Changed content:

- New apps send the English names and parameters in [data-model.md](../data-model.md); descriptions and result texts are English.
- Older apps keep sending the Indonesian specs; the server offers them to the model as they come and runs `resume` as today.
- Server code that refers to a device tool by name (slash commands, activity words) matches the new name or its legacy name.
- A device tool name still cannot equal a server tool name (now English): the server refuses such a body with `invalid_chat` as today.
- The request's `lang` stays the app's language code; it is now only the fallback for replies and plan lines.
