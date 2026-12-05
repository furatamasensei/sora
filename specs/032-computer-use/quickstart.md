# Quickstart: validate Computer use

## Automated (lead, PR gate only; no real model call)
- host: `cargo test -p sora-host --lib computer::` (fake screen, input, model: scaling at 100/150/200 %, action mapping, step/time/token caps, stop within 2 s, switch off, last 3 screenshots, batch rule).
- server (sorarin): `cargo test -p server --lib proxy:: meter::` (anthropic upstream, request guard, cost from usage, quota refusal) using `upstream_base()`.
- app: `flutter test test/features/computer_use/` (cubit, tile, setting row, consent sheet, bar; phone 360x740 and desktop 1280x800, text scale 1.6) and the chat activity label test.
- Style check: the `rg` line in `docs/ui-style-guide.md` over changed Dart files prints nothing.
- Windows real-desktop test by hand: `cargo test -p sora-host --lib computer::capture -- --ignored` (no model).

## Manual (debug desktop app, Windows, local sorarin with a mock Anthropic upstream first)
1. Settings and Integrasi show Kontrol komputer "Mati". Ask Sora to open Notepad: it says it cannot.
2. Turn on: explanation appears; Batal keeps off; Aktifkan turns on in both places.
3. Ask "buka Notepad dan ketik halo dunia" against the mock script: bar appears on top, Notepad gets the text, Sora reports done, bar closes.
4. Start a long mock task, press Ctrl+Alt+S: no action after 2 s, bar closes, Sora says dihentikan. Repeat with the Stop button and with the switch off.
5. Mock model that never finishes: ends at 40 steps with the plain cap message.
6. Real model (one sample, lead only, after pricing is fetched): a trivial task; read the real cost from the server usage record before any total.
