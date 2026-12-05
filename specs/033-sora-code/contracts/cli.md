# Contract: `sora` CLI and the engine configuration

## Commands (binary `sora`, crate `sora-code`)

| Command | Behaviour |
|---|---|
| `sora code` | sign in if needed, then run the OpenCode TUI in the current folder with the injected config |
| `sora code -p "<text>"` | one-shot: `opencode run --format default "<text>"` with the same config |
| `sora code usage` | prints `Sora Code: 37% terpakai. Terisi lagi tanggal 2026-12-31.` or `Sora Code belum tersedia di paketmu.` |
| `sora code models` | lists models, marking the main one and any with markup (`memakai kuota 2x lebih cepat`) |
| `sora code logout` | deletes the token file, calls `DELETE /code/v1/computers/{id}`, prints `Sudah keluar.` |
| `sora code --model <id>` | engine model `sora/<id>` |

Exit codes: 0 ok; 1 any failure (message already printed in Indonesian); the engine's own code is passed through.
All output of `sora` itself is plain Indonesian; it never prints codes, statuses, URLs of the server, or provider names
(except the sign-in screen's one supplier line, wording owner-set).

## Sign-in (first run)

1. `POST {SERVER}/auth/qr` → `{code, secret, expires_in}`. Print `Buka app Sora di HP, pilih Masuk di komputer, lalu pindai atau ketik kode: <code>` and a terminal QR of the same payload the desktop app's QR login shows (see `app/lib/features/auth/data/auth_repository.dart`, the only app file that calls `/auth/qr`; A4 copies its exact payload format and the phone's approve screen must accept it, proven in T002).
2. Poll `GET {SERVER}/auth/qr/{code}` with the secret every 2 s until `{token}` (200) or expiry (print `Kodenya kedaluwarsa. Jalankan lagi.`, exit 1). `202` = pending.
3. Generate `computer_id` (16 hex from the OS random source), `POST /code/v1/computers {id, name: <host name>}` with the token.
4. Write `<config dir>/sora/code.json` with owner-only permissions (0600 / user-only ACL).

On any later `401 code_computer_unknown` or `401 unauthorized` from the server (seen as the engine's error), the next `sora code` starts
the sign-in again; `sora code` also checks `GET /code/v1/usage` before launching (a 401 there triggers sign-in).

## Engine configuration injected for the child process only

The user's own OpenCode config and data are never modified. The config JSON is passed with the engine's inline-config mechanism
(env var proven by task T002; expected `OPENCODE_CONFIG_CONTENT`), or a private config directory if T002 finds none.

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "sora": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Sora Code",
      "options": { "baseURL": "<SERVER>/code/v1", "apiKey": "<token>", "headers": { "x-sora-computer": "<computer_id>" } },
      "models": { "<id>": { "name": "<name>" } }
    }
  },
  "model": "sora/<main id>",
  "enabled_providers": ["sora"],
  "share": "disabled",
  "autoupdate": false
}
```
- `models` is filled from `GET /code/v1/models` at launch (so a new model needs no release).
- `enabled_providers: ["sora"]` stops the engine from using any other provider the user has configured (all traffic must be metered);
  `share: disabled` keeps sessions off the engine's public sharing.
- Permissions stay at the engine's defaults (ask before shell and edits outside the project); `--auto` is never passed.
- The token is passed through the child's environment/config only, never on the command line (process lists).

## Engine installation

`sora code` looks for `opencode` on `PATH`; if absent it asks `Sora Code butuh OpenCode. Pasang sekarang? (y/n)` and downloads the
pinned release listed in `code/src/sidecar.rs` (`PINNED_OPENCODE`, version and SHA-256 filled by T002), verifies the hash, stores it
in the user data dir. No silent install; no bundling in the MVP.

## Fixed Rust signatures (lib `sora_code`, owner A4)

```rust
pub struct Saved { pub token: String, pub computer_id: String, pub server: String }
pub fn load_saved() -> Option<Saved>;
pub fn sign_in(server: &str, http: &dyn sora_core::Http) -> Result<Saved, String>;           // prints the QR flow, writes the file
pub fn engine_config(saved: &Saved, models: &[ModelInfo], model: Option<&str>) -> serde_json::Value; // exactly the JSON above
pub struct ModelInfo { pub id: String, pub name: String, pub main: bool, pub markup: f64 }
pub fn launch(saved: &Saved, model: Option<&str>, prompt: Option<&str>) -> Result<i32, String>;
```
`Http` is `sora_core::Http` (core/src/lib.rs:46, `send(method, url, headers, body) -> Result<(u16, Vec<u8>), String>`), with the `ureq`
implementation `sora_core::ureq_http::UreqHttp` (core/src/ureq_http.rs:6); `sign_in` takes `&dyn sora_core::Http`.
