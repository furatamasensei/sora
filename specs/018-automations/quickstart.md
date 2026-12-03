# Quickstart: Automations

Server (Sorarin worktree), against a local Postgres and a local fake provider:

```powershell
$env:CARGO_TARGET_DIR = "C:\Users\donny\dev\sorarin\target"
cargo test -p sorarin-server --test automations_tests --config "profile.dev.package.sorarin-server.codegen-units=255"
```

App (Sora worktree):

```powershell
cd app
& C:/Users/donny/dev/flutter/bin/flutter.bat gen-l10n
& C:/Users/donny/dev/flutter/bin/flutter.bat test test/features/automations/
```

By hand, on the phone: drawer → Otomasi → "Otomasi baru" → name "Ringkasan pagi", prompt "ringkas agenda & to-do
hari ini", Harian 07.00, Simpan. The row shows the next run. "Jalankan sekarang" puts a run on the server; reload
the list for its last result, and find the conversation in the drawer titled "Ringkasan pagi".
