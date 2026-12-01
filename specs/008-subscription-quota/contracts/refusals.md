# Refusal lines (all devices)

`core::net::blocked(err)` maps a failed call's error text to what the user hears or reads. Decided by `kode` in the
body, never by HTTP status alone.

| `kode` | Line |
|---|---|
| `langganan` | "Langganan kamu belum aktif. Buka app Sorarin di HP untuk berlangganan." |
| `kuota` (with `reset`) | "Kuota Sora bulan ini sudah habis. Terisi lagi tanggal {d MMMM}." (e.g. "31 Desember") |
| `kuota` (no `reset`) | "Kuota Sora bulan ini sudah habis." |

- TTS exemption: the server lets an `openrouter/chat/completions` TTS request through, unmetered and even when
  refused otherwise, when its only user text is exactly one of the lines above (date included). So voice mode and
  glasses speak the line (≈ $0.0005 each).
- Phone: chat shows the line as Sora's reply; voice mode speaks it.
- Glasses: speak it.
- Desktop: shown in the chat/status.
- App UI (Flutter): 402 `langganan` from any call → subscribe screen; `kuota` → snackbar with the line.
