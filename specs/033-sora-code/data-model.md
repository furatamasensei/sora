# Data model: Sora Code

## Server configuration (env, read once; closed when unset)

Parsed by A2 into `CodeEnv` (in `config/services.rs`) then `CodeSettings` (`services/code.rs`). Restart applies changes.

| Env | Meaning | Default |
|---|---|---|
| `CODE_BACKEND` | `openrouter` or `opencode_go` | unset = Sora Code closed for everyone |
| `CODE_MAIN_MODEL` | id of the main model, must be in `CODE_MODELS` | `deepseek-v4.1-flash` |
| `CODE_MODELS` | JSON array of `CodeModel` (below) | unset = closed |
| `CODE_QUOTA_USD_FREE`, `_PRO`, `_MAX`, `_ULTRA` | allowance per period in USD of charged cost | `0` = closed for that plan |
| `CODE_OPENCODE_KEYS` | comma list of pooled OpenCode Go keys (backend `opencode_go` only) | empty |
| `CODE_KEY_MAX_USERS` | users per pooled key | `1` ("one per user") |
| `OPENROUTER_API_KEY` | existing key (backend `openrouter`) | existing |

The allowance of a paid tier is NOT scaled by `Tiers::multiplier`: each plan has its own number (the owner said the
numbers come later; four env vars keep it simple). Referral bonus stacks do not apply to Sora Code.

## CodeModel (element of `CODE_MODELS`)

```json
{ "id": "deepseek-v4.1-flash", "name": "DeepSeek V4.1 Flash",
  "openrouter": "<id to fetch>", "opencode_go": "deepseek-v4.1-flash",
  "in_usd_per_m": 0.0, "out_usd_per_m": 0.0, "markup": 1.0, "min_tier": "pro" }
```

- `id`: what the agent sees and sends (`[a-z0-9._-]`, at most 48 chars); unique.
- `openrouter` / `opencode_go`: the supplier's own model name; a model with no name for the active backend is not offered.
- `in_usd_per_m`, `out_usd_per_m`: supplier price per million tokens ("price to fetch", research R9). Used for the cost when the
  supplier does not report one (`opencode_go`), and as a sanity cap check for `openrouter`.
- `markup`: charged = cost × markup; main model 1.0; must be at least 1.0 (a lower value is a config error).
- `min_tier`: lowest plan allowed (`free|pro|max|ultra`).

Validation at load: JSON parses, ids unique, main model present, markup >= 1.0, prices >= 0; any failure closes Sora
Code and reports once (never opens with a half-valid list).

## Allowance (usage)

Same `usage` table as the assistant, key `sub = "code:" + <sub>`, `period_end` from `play::period_of` (the plan's own
period; WIB month for Free). `usd` = sum of charged cost. Budget = `CODE_QUOTA_USD_<TIER>`.
Closed when the plan's budget is 0, the plan is `Access::Locked`, or the backend is unset.

## Charge (per call)

- `openrouter`: supplier-reported `usage.cost` (as `meter::SseCost`) × markup.
- `opencode_go`: `(prompt_tokens × in_usd_per_m + completion_tokens × out_usd_per_m) / 1e6 × markup` from the stream's last usage chunk
  (shortcut: cache-read discounts are ignored, so cached prompts are slightly over-charged; revisit when the
  supplier's cache price is fetched).
- Recorded through the existing `RecordAiUsage { sub: "code:<sub>", period_end, usd }` job after the stream; a failed or
  empty stream records 0.

## Computer registry (sealed blob kind `code_computers`, per user)

`[ { "id": "<16 hex>", "name": "<host name, <=60>", "created_at": <unix s>, "last_seen": <unix s> } ]`, at most 10 per
user (the 11th is refused with `code_computer_limit`; the user removes one first). The chat
route requires header `x-sora-computer` naming a row of the caller; deletion revokes (cache of 30 s as `app_caller` does).

## Key pool assignment (sealed blob kind `code_pool`, server-wide)

`{ "slots": [ { "key_index": 0, "users": ["<sub>", ...] } ] }`; a user's slot is sticky; a new user takes the first
slot with fewer than `CODE_KEY_MAX_USERS` users; none free → `code_busy`. A key cooled by an upstream 429 is skipped for
60 s in memory (the user's slot stays assigned; they get `code_busy` while it cools, never another user's key).

## Phase 3: coding task (sealed blob kind `code_jobs`, per user, expires 24 h)

`{ id, project, prompt, state: queued|running|asking|done|failed|cancelled, created_at, summary?, question?: {id, text, expires_at}, events: [{t, kind, text}] (last 50) }`.

## Phase 3: desktop host registration (sealed per user)

`{ computer_id, accepts_jobs: bool, updated_at }`; a host counts as online when it polled in the last 40 s.

## Client files

- `<config dir>/sora/code.json` (owner-only): `{ "token": "<session>", "computer_id": "<16 hex>", "server": "<url>" }`.
- Desktop (phase 3) `<config dir>/sora/code-projects.json`: `{ "<name>": "<absolute folder>" }`, edited only in the desktop UI.

## State transitions

Computer: absent → (register after sign-in) active → (DELETE) revoked/absent. Allowance: ok → (usage >= budget) used up →
(new period) ok. Task: queued → running → (asks) asking → running → done|failed; any → cancelled; queued older than 10 min → failed (`laptop_offline`).
