# Data model: Computer use

No server storage. Nothing about a task is stored.

## Setting (device, desktop SharedPreferences)
- `computer_use_enabled: bool` default false.
- `computer_use_consented: bool` default false (set when the user confirms the explanation; turning off keeps it, the explanation shows again only if the text version changes: `computer_use_consent_v = 1`).

## Task (host memory only, `host/src/computer/mod.rs`)
`{ text: String, started: Instant, steps: u32, state: Running|Done|Stopped|StepCap|TimeCap|Failed, tokens: u64, summary: String }`
- Limits (constants, `host/src/computer/mod.rs`): `MAX_STEPS = 40`, `MAX_SECS = 600`, `MAX_TOKENS = 1024`, `KEEP_SHOTS = 3`, `LONG_EDGE = 1280`, `JPEG_Q = 70`, `TASK_TOKENS_CAP` (default 600000, set after pricing).
- Transitions: Running to Done (model ends without tool_use), Stopped (user stop, switch off, hotkey), StepCap, TimeCap, TokenCap, Failed (capture/input/network/quota error after one retry).

## Messages (in memory while the task runs)
Anthropic `messages` array; image data of tool_result screenshots older than the last `KEEP_SHOTS` replaced by text.

## Server (no table)
Env `ANTHROPIC_API_KEY`, `COMPUTER_USE_MODEL` (default `claude-sonnet-5-5`), price table const in `meter.rs` (values to fetch). Usage recorded through the existing `RecordAiUsage` job.
