# Refusal lines (all devices)

`core::net::blocked(err)` maps a failed call's error text to what the user hears or reads. Decided by `kode` in the
body, never by HTTP status alone.

| `kode` | Line |
|---|---|
| `langganan` | "Langganan kamu belum aktif. Buka app Sorarin di HP untuk berlangganan." |
| `kuota` (with `reset`) | "Kuota Sora bulan ini sudah habis. Terisi lagi tanggal {d MMMM}." (e.g. "31 Desember") |
| `kuota` (no `reset`) | "Kuota Sora bulan ini sudah habis." |

- Phone: chat shows the line as Sora's reply; voice speaks it when TTS is still reachable — TTS is itself an AI call
  and is refused too, so the phone shows it as text and plays the error chime.
- Glasses: same; without TTS it logs the line and plays the error tone (firmware has no offline voice).
- Desktop: shown in the chat/status.
- App UI (Flutter): 402 `langganan` from any call → subscribe screen; `kuota` → snackbar with the line.
