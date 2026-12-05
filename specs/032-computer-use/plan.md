# Implementation Plan: Computer use

**Branch**: `032-computer-use` (sora) and `032-computer-use` (sorarin, server part) | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

## Summary

A Windows-only desktop tool `kendalikan_komputer(tugas)`. When the user has switched it on, the main model delegates a task to a bounded loop in the host (`host/src/computer/`): capture and scale the primary screen, ask Claude (computer toolset) through a new `anthropic` provider on the Sorarin proxy, perform the returned mouse/keyboard actions with `SendInput`, repeat until done, stopped or capped. A compact always-on-top bar with Stop (Flutter `window_manager`) and a global hotkey (Ctrl+Alt+S) are the always-available stop. Enable/disable and consent live in one Flutter cubit shown in Integrasi and Settings. Fixed interfaces: `contracts/anthropic-messages.md`, `contracts/host-interfaces.md`.

## Technical Context

**Language/Version**: Rust (host, hub, server), Dart/Flutter (app).

**Primary Dependencies**: host: `windows` 0.62.2 (already in `Cargo.lock`; features `Win32_UI_Input_KeyboardAndMouse`, `Win32_UI_WindowsAndMessaging`, `Win32_Graphics_Gdi`, `cfg(windows)` only), existing `image`, `sora_core::Http`. App: `window_manager` (already), `shared_preferences`, flutter_bloc, Rinf signals. Server: existing laravel-rust proxy.

**Storage**: none (device prefs only: two booleans). Nothing about tasks or screens is stored.

**Testing**: host unit tests with fake `Screen`, `Input`, `Ui` and fake `Http` (scaling math, action mapping, caps, stop, switch-off, keep-last-3-screenshots, batch failure rule, reply parsing); server tests with `upstream_base()` fake and request-guard cases; Flutter cubit + widget tests (phone and desktop sizes, text scale 1.6). One `#[ignore]` real-desktop test on Windows run by hand: capture + click on a throwaway window, no model call.

**Target Platform**: Windows desktop (Flutter + Rinf hub). Others show "unavailable".

**Performance Goals**: stop honoured within 2 s (SC-001); capture + scale < 150 ms; step latency dominated by the model call.

**Constraints**: no openssl/native-tls (the `windows` crate is pure FFI, `cfg(windows)`); `cargo hakari generate` after the feature change; no real paid call in any test; builds only by the lead at the PR gate.

**Scale/Scope**: one task at a time per device; 40 steps, 10 minutes, 3 screenshots in context.

## Constitution Check

- I Evidence: pricing and one real sample cost are fetched by the lead before totals (research R7); screenshot-scaling click accuracy is tested (SC-003) and the real-desktop test is run by hand. PASS.
- II Smallest change: reuses `extra_tools/run_extra`, `Host::cancelled`, `window_manager`, the proxy gate and `RecordAiUsage`, existing `image`. New code is only the loop, capture, input, hotkey, one provider. Bend: a second loop beside core's agent loop, because core's loop is capped at 6 steps and is OpenAI-format (R2). PASS with that note.
- III Privacy: no key in the app (session token only), nothing stored, hotkey armed only while a task runs, screen captured only during a task, consent text says the whole screen is sent to the AI. Screen content can contain secrets: bent knowingly (the user opts in; the vault cannot cover pixels). PASS with note.
- IV One codebase: loop and interfaces in `host` behind `Screen`/`Input` traits so macOS/Linux add backends; phone shows the entry as unavailable (mirrored with a note: no phone equivalent). PASS.
- V Plain Indonesian: endings, consent and bar text are plain Indonesian (all four languages). PASS.

Re-check after design: unchanged.

## Project Structure

```text
specs/032-computer-use/{spec,plan,research,data-model,quickstart,tasks}.md  contracts/ checklists/

sorarin/server/src/actions/proxy.rs     # PROVIDERS += anthropic, header per provider, cost branch, request guard call
sorarin/server/src/actions/meter.rs     # anthropic_cost, computer_request guard, price table const
sorarin/server/README or AGENTS.md      # ANTHROPIC_API_KEY, COMPUTER_USE_MODEL

host/Cargo.toml                         # windows crate features (cfg(windows))
workspace-hack/Cargo.toml               # via cargo hakari generate
host/src/lib.rs                         # pub mod computer;
host/src/computer/{mod,anthropic,capture,input,stop}.rs
host/src/assistant.rs                   # extra_tools + run_extra wiring (one place)
host/src/hub.rs                         # enabled/stop passthrough, listener
app/native/hub/src/signals/mod.rs       # UiCommand variants, ComputerState
app/native/hub/src/actors/desktop.rs    # handle SetComputerUse / StopComputer, send ComputerState
app/lib/features/computer_use/{bloc,view}/*   # cubit, tile, setting row, consent sheet, bar
app/lib/features/integrations/view/integrations_page.dart   # one line: desktop tile
app/lib/features/settings/view/settings_page.dart           # one line: setting row
app/lib/l10n/app_{en,id,ja,pt}.arb
```

**Structure Decision**: host-side loop (the device that owns the screen and input), server only forwards and meters, app only shows state and the switch.

## Teams

- **Server [BE-server]** (sorarin worktree `../sorarin-wt-032`): S1 proxy provider + guard + cost.
- **Host [BE-host]** (sora worktree `../sora-wt-032-backend`, this branch): H1 capture + scaling, H2 input (SendInput) + keymap, H3 loop + anthropic.rs + wiring in assistant.rs/lib.rs/Cargo.toml, H4 stop/hotkey + hub signals. H1, H2, H4 are independent files; H3 depends on the traits in `contracts/host-interfaces.md` only.
- **Frontend [FE]** (sora worktree `../sora-wt-032-frontend`): F1 cubit + prefs + signals bindings, F2 tile + setting row + consent sheet, F3 bar (window_manager) + chat activity label. Works against a fake cubit until the hub lands.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Second model loop in `host` | Needs 40 steps and Anthropic image tool results | Core loop: 6 steps, OpenAI format, images only as user turns |
| New `anthropic` proxy provider | OpenRouter rejects the computer tools | A function-tool imitation lowers accuracy; kept only as fallback |
