# Quickstart: Custom Instructions

## What to try

1. Settings → Instruksi, write "Aku Donny, tinggal di Nganjuk" in "Tentang kamu".
2. Send "siapa aku?" in a new chat; Sora uses the name and town.
3. Write "Jawab satu kalimat saja" in "Cara Sora menjawab"; ask a broad question; the reply is short.
4. Open another signed-in device: both fields hold the same text.
5. Clear a field; the next reply no longer reflects it.

## Automated checks

```powershell
cargo test -p sora-core --lib agent::tests::prompt_carries_the_owners_instructions_and_facts
cargo test -p sora-core --lib agent::tests::remembering_off_drops_the_facts_the_tool_and_its_line_but_keeps_the_instructions
cargo test -p sorarin-server --test storage_tests prefs
C:\Users\donny\dev\flutter\bin\flutter.bat test test/features/memory/memory_pages_test.dart
```

## Expected

- The prompt tests show both sections, and the switch-off test still shows "Tentang pengguna".
- The `/prefs` test shows the same `about`/`style` with a device token.
- The page test types into "Tentang kamu", sees the counter, and the saved text reaches `/settings`.