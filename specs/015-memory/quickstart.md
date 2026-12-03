# Quickstart: Memory

## What to try

1. Sign in and say "namaku Donny, panggil Don". Sora answers and adds a short "aku ingat ya".
2. Start a new talk and ask "siapa namaku?"; the name is used without repeating it.
3. Settings → Memori: the fact is in the list; delete it, start a talk, Sora no longer knows it.
4. Turn "Sora boleh mengingat" off; mention a name; no fact is saved. Turn it on; old facts return.
5. Ask Sora to remember a password: nothing is stored.

## Automated checks

```powershell
# core
cargo test -p sora-core --lib memory::

# server (from the Sorarin worktree; reuse the main tree's target as AGENTS.md describes)
cargo test -p sorarin-server --lib actions::accounts::memory
cargo test -p sorarin-server --test storage_tests memories
cargo test -p sorarin-server --test storage_tests prefs

# app
C:\Users\donny\dev\flutter\bin\flutter.bat test test/features/memory
```

## Expected

- Every Rust test above passes.
- The Flutter tests pass: repository parsing and saves, cubit rollback, the memory page's delete and forget-all, the
  instructions page's counter and save.
- `flutter analyze lib/features/memory` reports no issues.