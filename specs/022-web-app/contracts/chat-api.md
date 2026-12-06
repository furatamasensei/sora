# Contract: `POST /chat`

One turn of Sora on the server for a browser tab.

- **Auth**: `Authorization: Bearer <session>`, a phone or computer session (a device token is refused).
- **Middleware**: `app_caller`, `app_subscription`, `Throttle::per_minute(20).bucket("chat")`,
  `LimitBody::bytes(8 * 1024 * 1024)`, `Timeout::none()`.
- **Request**: JSON, see `data-model.md`.
- **Response**: `200 text/event-stream` with one body of `data:` frames; `cache-control: no-store`.
- **Refusals**: JSON as listed in `data-model.md`, never a partial stream.
- **Charging**: each provider call records its real `usage.cost` against the subscription period, exactly as the
  proxy and the automations do; a free account is not charged and has no quota.

## Events

| kind | meaning | page |
| --- | --- | --- |
| `start` | a reply is being written | opens the reply bubble |
| `activity` | a tool is about to run | the "sedang membaca to-do…" line |
| `part` | the reply's text | fills the bubble |
| `done` | the turn ended, `text` is the stored form | ends the bubble, lets it be rated |
| `failed` | nothing usable came back, `text` is the app's code | the plain failure line |