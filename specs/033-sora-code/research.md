# Research: Sora Code

Paths: `S:` = `C:\Users\donny\dev\sorarin\server\src`; `A:` = this worktree. Web pages read 2026-12-05 through a fetch tool that summarises pages: quotes below are what that tool returned (each at most 125 characters, so long clauses are partly paraphrased). The lead MUST re-read the Terms page itself before any decision (R1).

## R1 Do OpenCode's terms allow holding subscriptions for users? (BLOCKER, documented not resolved)

Sources: <https://opencode.ai/legal/terms-of-service> ("Terms of Use", effective Nov 25, 2026), <https://opencode.ai/docs/go/>, <https://opencode.ai/docs/zen/>.

Terms of Use, section "Are there restrictions in how I can use the Services?":
- Item 14: "resells, sublicenses, or otherwise makes the Services, or any account, API key, credentials, or Credits" (the tool's paraphrase: barred toward outsiders unless OpenCode approves in writing).
- Item 4: "creates, maintains, or uses accounts in bulk, or creates, maintains, or uses multiple accounts to circumvent" (limits, billing, suspensions, policies). The owner buying several subscriptions "one per user" is close to this wording when the purpose is to multiply limits.
- Item 5: "automatically or programmatically extracts data or Output (defined below);" (a server relaying other people's requests may fall under it).
- Section "What are the basics of using OpenCode?": "You will only use the Services for your own internal use, and not on behalf of or for the benefit of any third party".
- Section "Prepaid Credits": "Credits may not be sold, transferred, or shared, and any attempt to do so is a violation of these Terms."
- Section "Usage Limits": "We may set and adjust limits on your use of the Services, including limits on account balances" and limits "are not guaranteed minimums and may change at any time".
- Termination: "A violation of any of the foregoing is grounds for termination of your right to use or access the Services."

Go page (<https://opencode.ai/docs/go/>): Go $10/month, Go Plus $40/month, Go Teams "$20/member/month" with "2-member minimum"; "Every member gets their own limits"; limits: 5-hour "20% of your monthly allowance", weekly "50% of your monthly allowance" (resets Monday 00:00 UTC); it is "designed for OpenCode and other coding agents" and "Traffic is monitored for abuse that degrades the experience for other users"; on Go/Go Plus the plan covers "the member who subscribes and the workspace's API keys"; direct API base `https://opencode.ai/inference/go`, usage at `https://opencode.ai/inference/go/v1/usage`; model ids `opencode-go/<model-id>`. DeepSeek V4.1 Flash and V4 Pro are "restricted models": an owner/admin must select "Global" under "Regions" to enable them.

Zen page (<https://opencode.ai/docs/zen/>): pay-as-you-go ("You are charged per request and can add credits"), "A processing fee of 4.6% + $0.31 is added to each credit purchase"; "budgets cap monthly spend for the workspace and each member"; owners/admins "can invite members, choose enabled models, set budgets, and connect their own providers". The page does not address reselling.

Reading: the Terms read against a design where the server holds subscriptions and serves other people's requests with a markup (items 14, 5 and the "internal use ... not on behalf of any third party" sentence). The only stated exception is OpenCode's written approval. Zen credits cannot be resold either, so Zen is not a clean fallback.

Design consequence (FR-008, FR-018): a `CodeBackend` switch in the server config. `openrouter` (direct per-token, the supplier the server already resells for the assistant, with the cost reported per call) is the default and the production path until the owner gets written approval from OpenCode (the Zen page lists help@anoma.ly as the contact) or decides otherwise. `opencode_go` (pooled subscription keys) is built behind the same trait but disabled for real users. Whether OpenRouter's own terms allow metered resale inside an app is already the situation of the assistant (S:actions/proxy.rs:20-36) and is out of scope here, but the owner should confirm it for coding traffic (task T001 records the answer).

## R2 OpenCode CLI/server as the agent engine

Local `opencode v2.4.2` (`opencode --help`, 2026-12-05):
- `opencode run [flags] [message...]`: `--continue/-c`, `--session/-s`, `--fork`, `--worktree/-w`, `--model/-m provider/model#variant`, `--agent`, `--format default|json`, `--file/-f`, `--title`, `--archived`, `--thinking`, `--auto` (auto-approve permissions not explicitly denied). Global: `--standalone` (private server), `--server <url>` (connect to a server), `--log-level`.
- `opencode serve [flags]`: "Start the v2 API and web server", flags `--hostname`, `--port`, `--cors`, `--service`, `--stdio`.
- HTTP API reference <https://opencode.ai/docs/server/> (OpenAPI 3.1, 205 operations): `GET /api/info`; `POST /api/pair` ("short-lived, single-use code for a /auth/connect/:code pairing link") and `GET /auth/connect/{code}` ("a session token to use as the password"); `GET/POST /api/session`; `POST /api/session/{id}/prompt` ("Returns once the message is queued, not when the agent finishes"); `GET /api/session/{id}/message`; `/interrupt`, `/fork`, `/model`, `/compact`; `GET /api/experimental/session/{id}/log` with `follow=true` (durable event log, then live events); `POST /api/experimental/session/{id}/wait`. The page showed no permission-reply route in the part read (first 100000 of 363030 characters): the panel and phone phases start with spike T019 that reads the rest.
- <https://opencode.ai/docs/cli/> lists only the basics; `OPENCODE_DB` is the one env var shown. How to inject provider config without touching the user's own config (env var such as `OPENCODE_CONFIG_CONTENT`, or a config path) is NOT confirmed here: task T002 is a spike that proves it on a real run before anything depends on it. Fallback if unavailable: write a private config dir and set the data/config directories for the child process only.
- This project's own evidence about the OpenCode Go endpoint: it rejects generic user agents ("OpenCode Go rejects generic HTTP-library user agents (Cloudflare 1010)", A:core/src/net.rs:5, UA `sora/0.1`) and requires an `x-opencode-session` header "(routing + prompt cache)" (A:core/src/agent.rs:197, :534-541). The server's relay for the `opencode_go` backend must send both.

Decision: do not write a new agent loop. Run the OpenCode CLI as a sidecar and point it at Sorarin's server as an OpenAI-compatible provider (`{SERVER}/code/v1`, bearer = the user's Sora session). The engine never sees a provider key (FR-003). Reasons: smallest change (constitution II); it brings file tools, permissions, TUI, session store and an HTTP API for the panel and IDE phases for free. Alternative rejected: extend `core/src/agent.rs` (2196 lines, built for voice/assistant tools) into a coding agent: weeks of work duplicating a mature agent.
Licence of the OpenCode CLI (redistribute vs "user installs it"): price/licence to fetch, task T002 (the code path installs nothing silently: the first run asks and downloads the pinned release; no bundling in MVP).

## R3 How the server meters and tiers today (what to reuse)

- Proxy: `S:actions/proxy.rs` `forward` (:63-251). Provider table `PROVIDERS` (:20-36). A comment at :27 says "only calls whose cost the server can count (specs/008-subscription-quota): no OpenCode, no Groq chat", and a test (:287) keeps `opencode/chat/completions` closed: the assistant proxy must stay closed for OpenCode, so Sora Code gets its own route and handler, not a new row in that table.
- Gate order to copy: BYOK first (:84-88; not used for code in MVP), then `play::access` (:89), tier (`play::tier_of`), bonus (`records::bonus_stacks`, :102), period (`play::period_of`, :103), `records::usage_get(sub, end) >= tiers.budget(...)` (:104-109) → 402 `quota_exceeded` with reset (`quota_used_up`, :57; `play::date_wib`).
- Model rewrite: `meter::with_model(body, model)` adds `usage.include` (S:actions/meter.rs, `with_model`); `Tiers::model_for` (S:services/tiers.rs:174-186) never lets a tier reach a model it may not pay for. Sora Code needs the same rule with its own list.
- Charge: streamed replies are scanned by `meter::SseCost` for OpenRouter's `usage.cost` and recorded through the queued job `RecordAiUsage` (S:jobs/record_ai_usage.rs → `records::usage_add`, S:actions/records.rs:750-758: `INSERT ... ON CONFLICT (sub, period_end) DO UPDATE SET usd = usage.usd + ...`). OpenCode Go bills a subscription, not per call, so there is no per-call cost: cost = tokens × configured price (the stream's final `usage` chunk with `stream_options.include_usage`).
- Tiers: `Tier` Free/Pro/Max/Ultra (S:actions/tiers.rs:7-12), `Tiers::multiplier/budget/quota_usd` (S:services/tiers.rs:96-114), prices and models are server config (S:services/tiers.rs:1-3, :53-74, `TiersEnv` in S:config/services.rs), runtime overrides in S:services/overrides.rs. Sora Code adds its own env section in the same style (`CodeEnv`), not new tier logic.
- Separate allowance without a migration: store Sora Code usage in the same `usage` table under `sub = "code:" + sub` (shortcut: reuses the table and the existing `RecordAiUsage` job unchanged, so the assistant's allowance is untouched; upgrade to a `kind` column only if reporting by kind is ever needed).
- Provider keys are env vars read through `sorarin.keys()` (S:services/sorarin.rs:85, S:config/sorarin.rs:16, S:config/services.rs:41 `OPENCODE_API_KEY`). The pooled backend adds `CODE_OPENCODE_KEYS` (comma list) in the same way.
- Routes: protected group `route.middleware(app_caller).middleware(app_tier).group(...)` (S:routes/mod.rs:46), `app_caller` accepts a session or a device token (S:http/middleware/app_caller.rs:14-45).

## R4 Signing the terminal and desktop in (pairing phone → computer)

- QR login already exists: `POST /auth/qr` (rate limited), `GET /auth/qr/{code}` poll with a secret that is never in the QR, `POST /auth/qr/approve` from the signed-in phone (S:routes/mod.rs:38-44, :110; S:http/handlers/qr_logins.rs:1-3, :65 returns `{code, secret, expires_in}`, :114 the poll returns `{token}` once approved, single use). The computer gets "its own session for the same account" (30 days, S:actions/auth.rs:14). The phone app already has the approval screen.
- Decision: the CLI uses this flow unchanged (zero server change for sign-in). It prints the code and a terminal QR and polls. Token stored in the OS user config dir with owner-only permissions.
- Rejected: glasses pairing (`/devices/pair-code`, `/devices/claim`, S:http/handlers/devices.rs): the glasses feature was removed (spec 022), it needs a phone screen that no longer exists, and a device token is listed as glasses.
- Sessions are stateless encrypted tokens (S:actions/auth.rs:37-45, `exp` only), so one computer cannot be revoked by itself. Decision: a small computer registry on the server (`/code/v1/computers`, sealed blob); the chat route requires `x-sora-computer` to name a registered computer. In the MVP `sora code logout` removes it; the phone list (T025) arrives in phase 2.
- Hardening for later (not MVP): a narrower token scope for the CLI (the QR session is a full session).

## R5 Desktop host for the agent

- The desktop app's Rust side: `host/` crate (UI-free, `sora-host`: cpal, whisper, ort, nokhwa; heavy) and `app/native/hub/src/actors/desktop.rs` (rinf actor, `Msg` loop, `apply`, `snapshot`). Workspace members: `core`, `host`, `app/native/hub`, `workspace-hack` (A:Cargo.toml:3).
- Decision: a new small crate `code/` (`sora-code`: lib + bin `sora`, deps `serde_json`, `ureq` with rustls, `sora-core` for `pairing::SERVER` and `net::UA`; no `sora-host`) so the terminal CLI does not link audio/vision/ML. Both the CLI and the desktop actor use the lib (sidecar start/stop, config, login). Add to the workspace and run `cargo hakari generate` (no openssl: constitution build rules).
- Sidecar lifecycle: start `opencode serve --hostname 127.0.0.1 --port <free> ` with a random password (the `/api/pair` flow), bound to loopback only; the app talks to it over HTTP; kill on exit. MVP CLI does not use `serve`: it execs the OpenCode TUI (`opencode`) with the injected config, or `opencode run` for a one-shot (`sora code -p "..."`).

## R6 Data and privacy

- Constitution III: provider keys never on devices (FR-003); the server sees prompts only in transit and stores none (FR-010). OpenCode's docs: providers "follow a zero-retention policy and do not use your data for model training," with exceptions for OpenAI, Anthropic, Google and xAI APIs (30 days or more) and some free models (<https://opencode.ai/docs/zen/>); Go lists DeepSeek V4.1 Flash with 0 days retention and a ZDR agreement "valid through December 31, 2026" (<https://opencode.ai/docs/go/>). OpenRouter retention differs by upstream: shown to the user as one line at first sign-in (plain Indonesian), wording to be set by the owner.

## R7 Phone → desktop (phase 3)

- The server has no push channel (no websocket or SSE in the routes; S:routes/mod.rs). Decision: long-poll job queue on the server. The desktop opts in and polls `GET /code/jobs/next?wait=25`; the phone's assistant creates a job through a confirmed `rencana` plan (spec 029's gate: `core/src/integrations.rs` `check_plan`, `core/src/tools.rs`); the desktop posts events; the phone reads them. Reasons: reuses plain HTTP and the existing session auth; no new infrastructure; the job text is stored sealed with a 24 h expiry.
- Safety: only project names the user registered on that desktop (name → folder map kept on the desktop; the phone sends a name); the agent runs with permissions on (never `--auto`); permission questions travel to the phone as plans; no answer in 5 minutes = deny.

## R8 IDE extensions (phase 4)

- Decision: an extension is a thin launcher: VS Code `Terminal.sendText("sora code")` in a terminal rooted at the workspace folder; JetBrains a tool-window action running the same command. No protocol of our own. Whether OpenCode offers an editor protocol (ACP) worth using instead is a task-T032 spike; not assumed.

## R9 Prices and numbers (never from memory: "price to fetch")

| Item | Where it is set | Status |
|---|---|---|
| DeepSeek V4.1 Flash input/output per million tokens, via OpenRouter | `CODE_MODELS` env | price to fetch (`curl -s https://openrouter.ai/api/v1/models`), then ONE real sample read from `usage.cost` |
| DeepSeek V4.1 Flash on OpenCode Go (token price for the cost table) | `CODE_MODELS` env | price to fetch (OpenCode console models endpoint; the Zen page showed one figure per model but it is the pay-as-you-go price, not the subscription's) |
| Each other offered model's price | `CODE_MODELS` env | price to fetch |
| Markup per model | `CODE_MODELS` env | owner decision, later |
| Allowance per plan (USD-equivalent per period) | `CODE_QUOTA_USD_PRO/MAX/ULTRA` | owner decision, later; default 0 = closed |
| OpenCode Go plan prices ($10 / $40 / $20 per member) | reference only | price to fetch again at purchase time |
| Terminal QR rendering | crate choice | no paid API |

Per the constitution, any real-money sample is ONE request with the exact payload, its real cost read, then totals computed (T003 includes it for the direct backend).
