# Quickstart: validate Sora Code

## Automated (the lead runs these once, at the PR gate)
- sorarin: `cargo test -p server --lib code::` (cost, markup, closed-by-default, key pick, SSE usage, gate order, relay with a fake upstream for both backends).
- sora: `cargo test -p sora-code` (config JSON, sign-in poll states, token file permissions, installer hash check, usage line).
- Phase 2+: `flutter test test/features/code/` (phone + desktop, text 1.6); style `rg` line of `docs/ui-style-guide.md` empty.
- `cargo tree -i openssl-sys --target aarch64-linux-android` (in `app/native/hub`) matches nothing; `rg -n "OPENCODE_API_KEY|Bearer " code/` finds no key.

## Server config for a local run (values from T003, never from memory)
```
CODE_BACKEND=openrouter
CODE_MAIN_MODEL=deepseek-v4.1-flash
CODE_MODELS=[{"id":"deepseek-v4.1-flash","name":"DeepSeek V4.1 Flash","openrouter":"<id from /api/v1/models>","in_usd_per_m":<fetched>,"out_usd_per_m":<fetched>,"markup":1.0,"min_tier":"pro"},
             {"id":"<other>","name":"<other>","openrouter":"<id>","in_usd_per_m":<fetched>,"out_usd_per_m":<fetched>,"markup":2.0,"min_tier":"max"}]
CODE_QUOTA_USD_PRO=0.05      # tiny on purpose, to reach the refusal fast
```

## Manual (debug server, a paid test account, a clean terminal)
1. `sora code usage` before sign-in prompts sign-in; the QR/code appears; approve in the phone app; it continues.
2. `sora code` in an empty folder; ask "make hello world in Rust and run it": file created, command asked then run; `sora code usage` percent moved.
3. `sora code models` shows the marked-up model with its rate line; run the same task on it: percent moves about twice as fast.
4. Keep going until refused: plain line with the reset date; `sora code usage` reads 100%.
5. Unset `CODE_BACKEND`: `sora code` says Sora Code belum tersedia; nothing is charged.
6. Set `CODE_BACKEND=opencode_go` with a test key (only if T001 allows a test; otherwise fake upstream): same session answers and charges `code:<sub>`.
7. Phase 2: remove the computer from the phone list; the next model call prints "Komputer ini sudah dikeluarkan".
8. Check the server log has no prompt text (only model, tokens, cost).
