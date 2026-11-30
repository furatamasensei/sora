# Contract: phone tool `lokasi_sekarang` (hidden)

Runs on the phone (Dart). Not listed in the tool specs given to the model.

**Callers**: the phone's Rust hub (`PhoneHost::run_extra`) and the glasses (`phone::call` over BLE).

**Args**: `{}`

**Result (ok)**: `"<lat>,<lon>"` with 6 decimals, e.g. `"-6.914744,107.609810"`.

**Result (error)**, one of:
- `"izin lokasi belum diberikan"`: permission missing; no fix attempted.
- `"lokasi tidak tersedia"`: the fix timed out (8 s) and no last-known position exists.

A timed-out fix returns the last-known position when one exists.
