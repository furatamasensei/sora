# Sora and the notes: folders, writes, privacy, clarifying

## Intent

Sora (the voice assistant, `core/src/agent.rs` + the `catatan` tool in `core/src/memos.rs`) works with every note
the user has, in any folder at any depth, and can create and tidy notes and folders when asked. Secrets in notes
never reach outside services (the LLM, the TTS model, web search), yet Sora can still give them to the user. When a
request is genuinely ambiguous Sora asks one short question; otherwise it just does the obvious thing.

## Goals

- **Read everything.** `list`, `search` and `show` cover every note regardless of folder depth (today they already
  do, but without saying where a note lives). Each note line carries its folder path (`"folder": "Kerja/Proyek"`,
  absent at the top). `list` takes an optional `folder` path and then lists that folder's notes and sub-folders.
- **Folders for Sora.** New `folders` action: every folder as a path with its note count.
- **Write.** `add` takes an optional `folder` path; a missing folder along the path is created, and the result says
  so (`"created_folders": [...]`) so Sora can mention it. New actions: `move` (a note or folder `id` to a `folder`
  path, `""` = the top), `folder_add` (path), `folder_rename` (path, new name), `folder_delete` (path; its contents
  move up, same rule as the app). Existing `append`, `update`, `pin`, `unpin`, `delete` keep working on notes.
- **Ambiguity is detected, not guessed.** A note or folder named by title that matches more than one (case-
  insensitive) returns an error that lists the candidates with their folder paths and tells Sora to ask the user
  which one. Folder paths match case-insensitively per segment.
- **Privacy (option A, chosen by the user).** Secrets in note text sent to the LLM are replaced by stable
  placeholders `⟦rahasia-N⟧`. The phone keeps the mapping for the conversation session and puts the real values back:
  - in the chat shown on screen (`Event::Reply`),
  - in arguments of tools that run on the user's own devices (note writes, lists, messages, calendar, laptop browser
    typing), so a note Sora edits never ends up containing a placeholder,
  - **not** in speech: the TTS is a cloud model, so a placeholder is spoken as "(lihat di layar HP)",
  - **not** in `cari_web` / `cari_tempat` queries (third-party search).
- **What counts as a secret** (detected in note title and body, line by line):
  - a value after a keyword: password, kata sandi, sandi, passcode, pin, otp, kode (verifikasi|otp|akses|keamanan),
    cvv, cvc, token, api key, secret, kunci, seed, recovery, mnemonic, rekening/no. rek, nik, npwp, followed by
    `:`, `=`, `-` or a space and a value; the value (to end of line, trimmed) is the secret;
  - payment card numbers: 13–19 digits (spaces/dashes allowed) that pass Luhn;
  - well-known key shapes: `sk-…`, `ghp_…`, `github_pat_…`, `AKIA…` (16 more), `xox[bp]-…`, a JWT (`eyJ….….…`);
  - a 16-digit NIK on its own.
  Phone numbers and emails are not redacted (Sora uses them to call and message).
- **Clarifying, not nagging.** The system prompt gains one rule for notes: act on the most reasonable reading and say
  what was done; ask one short question only when the tool reports several matches, or when a delete/overwrite
  target is unclear. Never ask to confirm something the user said plainly.

## Non-goals

- Redacting what the user says aloud (it already went through cloud speech-to-text) or other tools' output.
- Redacting to-do lists (`daftar`).
- A secret marker set by hand in the app.

## Constraints

- One Rust core (`core/`) serves phone, desktop and glasses; the redaction lives there so every device gets it.
- Notes stay one flat `/memos` map (folders are `{folder: true, title, in?, color?, pinned?}` entries, notes carry
  `in`); Sora's writes use the same shape the app does, with `updated` unchanged on moves and renames.
- Paid AI APIs are never called in tests: mocked `Http` only.

## Calls made in review (builder's, open to correction)

- **Speech everywhere, glasses included:** a placeholder is spoken as "(lihat di layar HP)". Every device runs the
  same core, so the vault and the speech rule apply on phone, desktop and standalone glasses alike; on the glasses
  the restored reply reaches the phone app through the existing events.
- **Restore only into an allowlist** of tools that act on the user's own devices: `catatan` (writes), `daftar`,
  the phone's message/call/calendar/music/navigation tools, and laptop `browser_ketik`. Every other tool, and any
  tool added later, gets the placeholder (`baca_lampiran`, camera, `buka_di_laptop`, searches send text outside).
- **Logs:** `Event::Tool` keeps the placeholders (it is logged before restoring). `Event::Reply` carries the restored
  text, since it is how the chat is shown; it only travels between the user's own devices (no event or log is sent
  to the server; checked: no upload path in `server/`, `firmware/`, `host/`).

## Approaches

1. **Placeholders restored on the device (picked by the user, option A).** Privacy plus usefulness; costs a session
   mapping and restore points (reply display, local tool args, note writes).
2. Permanent redaction (option B): simplest, but Sora could never tell the user their own Wi-Fi password.
3. Ask before sending each note to the LLM: safest, but turns every notes request into a confirmation.

Where the vault lives: in the `Agent` (one per conversation session, reset with it), applied to `catatan` results
when they enter history. Set aside: redacting inside `memos.rs`, which cannot see replies or other tools' args.

## Left to the builder

- Placeholder numbering details, exact keyword regexes within the list above, the shape of the ambiguity error text,
  how the folder path is rendered in `list`/`search` lines.
