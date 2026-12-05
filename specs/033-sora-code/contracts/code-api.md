# Contract: Sora Code server API

Base: the Sorarin server. All routes are in the protected group (`app_caller` + `app_tier`): `Authorization: Bearer <session>`.
Errors use the OpenAI error shape so the OpenCode engine prints `error.message` as is (plain Indonesian):

```json
{ "error": { "message": "<plain Indonesian>", "type": "sora_code", "code": "<code>" }, "reset": "2026-12-31" }
```
`reset` only on `code_quota_exceeded`. Phone/desktop app screens map `code` to localized strings (never show `code`).

| code | HTTP | message |
|---|---|---|
| `code_not_available` | 402 | Sora Code belum tersedia di paket kamu. Buka app Sora di HP untuk upgrade. |
| `code_quota_exceeded` | 402 | Kuota Sora Code bulan ini sudah habis. Terisi lagi tanggal {reset}. |
| `code_computer_unknown` | 401 | Komputer ini sudah dikeluarkan. Jalankan sora code lagi untuk masuk. |
| `code_model_not_allowed` | 400 | Model itu tidak tersedia di paket kamu. |
| `code_busy` | 503 (+`Retry-After: 30`) | Sora Code lagi penuh, coba lagi sebentar. |
| `code_unreachable` | 502 | Sora Code lagi nggak bisa dibuka, coba lagi nanti. |
| `code_computer_limit` | 409 | Terlalu banyak komputer. Keluarkan satu dulu dari app Sora di HP. |
| `code_bad_request` | 400 | Permintaan tidak dikenali. |
| `unauthorized` | 401 | (existing `unauthorized()`) |

## POST /code/v1/computers  (register this computer, after sign-in)
Request `{ "id": "<16 hex>", "name": "<host name, <=60>" }` → `201 { "id": "...", "name": "..." }`; idempotent for the same id (updates name, `last_seen`). `409 code_computer_limit`.

## GET /code/v1/computers  → `200 [ { "id", "name", "created_at", "last_seen" } ]`
## DELETE /code/v1/computers/{id} → `204`; unknown id `404`.

## GET /code/v1/models  → `200` (OpenAI list shape)
Models allowed for the caller's plan on the active backend; empty list + `code_not_available` is NOT used here (returns `402 code_not_available`).
```json
{ "object": "list", "data": [ { "id": "deepseek-v4.1-flash", "object": "model", "name": "DeepSeek V4.1 Flash", "main": true, "markup": 1.0 } ] }
```
(`markup` lets the CLI/panel say "memakai kuota 2x lebih cepat"; no USD prices are ever exposed.)

## GET /code/v1/usage  → `200`
```json
{ "available": true, "percent": 37, "reset": "2026-12-31", "main": "deepseek-v4.1-flash" }
```
`percent` = `play::percent(used, budget)`, `reset` = `play::date_wib(period_end)`. `available:false` when closed for the plan (percent 0, no reset).

## POST /code/v1/chat/completions  (OpenAI chat completions, streamed or not)
Headers: `Authorization: Bearer <session>`, `x-sora-computer: <id>`; body is the OpenAI body. The server reads only `model`,
`stream`, `messages` (forwarded untouched), `tools`, and forces `stream_options.include_usage = true`.

Gate order (first failure wins, nothing is charged for a refusal):
1. backend unset / settings invalid → `code_not_available`
2. `x-sora-computer` missing or not in the caller's registry → `code_computer_unknown`
3. `play::access == Locked` or plan budget is 0 → `code_not_available`
4. `usage_get("code:"+sub, period_end) >= budget(plan)` → `code_quota_exceeded` + `reset`
5. `model` not in the plan's list (`min_tier`) → `code_model_not_allowed` (an empty/absent model means the main model)
6. backend `opencode_go`: key slot for the user; none free or cooled → `code_busy`

Relay: `openrouter` → `https://openrouter.ai/api/v1/chat/completions` with `OPENROUTER_API_KEY`, `model` = the model's `openrouter` name,
`usage: {include: true}`. `opencode_go` → `https://opencode.ai/inference/go/v1/chat/completions` (path to be proven in T002/T003) with the
slot's key, `User-Agent: sora/0.1`, `x-opencode-session: sora-<computer id>`, `model` = the `opencode_go` name. Upstream status and the
SSE stream pass through unchanged except upstream 429/5xx/network errors, which become `code_busy` / `code_unreachable` with no upstream text.
The reply `model` field is left as the supplier sends it.

After the stream: charge per data-model.md and dispatch `RecordAiUsage`. Server logs: user hash, model id, tokens, cost, status, never bodies.

## Phase 3 (phone → desktop), same group

- `PUT /code/v1/host` `{ "computer_id", "accepts_jobs": true|false }` → 204 (desktop toggle).
- `GET /code/v1/jobs/next?wait=25&computer_id=<id>` (desktop long poll) → `200 {job}` | `204`.
- `POST /code/v1/jobs` (phone, only after a confirmed plan) `{ "project": "<name>", "prompt": "<text, <=4000>" }` → `201 { "id", "state": "queued" }`; `409 laptop_offline` when no host polled in 40 s.
- `POST /code/v1/jobs/{id}/events` (desktop) `{ "kind": "progress|ask|done|failed", "text": "...", "question_id"?: "..." }` → 204.
- `GET /code/v1/jobs/{id}` (phone) → `{ id, project, state, summary?, question?: {id,text}, events:[...] }`.
- `POST /code/v1/jobs/{id}/answer` (phone) `{ "question_id", "allow": true|false }` → 204; unanswered after 300 s = deny.
- `DELETE /code/v1/jobs/{id}` → cancel, 204.
Errors: `laptop_offline` 409, `project_unknown` 400 (the desktop answers unknown names with a `failed` event), `job_not_found` 404.
