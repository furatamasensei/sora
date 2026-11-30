# Sora notes: folders, writes, privacy Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Sora reads every note with its folder path, creates and tidies notes and folders, never sends note secrets
outside, and asks only on real ambiguity.

**Architecture:** a `Vault` (new `core/src/redact.rs`) swaps secrets for `⟦rahasia-N⟧` in `catatan` results as they
enter the agent's history and swaps them back on the way out (shown reply, allowlisted local tool args); speech gets
"(lihat di layar HP)". `core/src/memos.rs` learns folders.

**Tech Stack:** Rust (`sora-core`), `regex` if already a dependency, else hand-written scanning.

**Spec:** `docs/superpowers/specs/2026-11-24-sora-notes-folders-privacy-design.md`

## Global Constraints
- No paid API in tests (mocked `Http`). No new dependency that pulls openssl (AGENTS.md).
- Placeholder form `⟦rahasia-N⟧`, N from 1 per session; spoken form `(lihat di layar HP)`.
- Restore allowlist: `catatan`, `daftar`, `kalender`, `balas_pesan`, `telepon`, `pasang_alarm`, `browser_ketik`.
- Folder entries `{folder: true, title, in?, color?, pinned?, updated}`; moves/renames keep `updated`.

## Review Focus
- The same secret read twice gets the same placeholder (no N drift between turns). Test in Task 1.
- Sora appends to a note holding a secret: the saved body has the real value, not the placeholder. Test in Task 3.
- A title shared by two notes in different folders: `show` errors with both paths instead of picking one. Test in Task 2.
- A folder path with different case (`kerja/proyek`) finds `Kerja/Proyek`. Test in Task 2.
- A Luhn-failing 16-digit number (an order id) is not redacted. Test in Task 1.

---

### Task 1: `Vault`
**Files:** create `core/src/redact.rs`, register in `core/src/lib.rs`.
**Produces:** `#[derive(Default)] pub struct Vault`; `fn redact(&mut self, text: &str) -> String`;
`fn restore(&self, text: &str) -> String`; `fn spoken(&self, text: &str) -> String`; `fn restore_json(&self, v: &Value) -> Value` (every string inside).
- [ ] Tests: `password: hunter2` → `password: ⟦rahasia-1⟧`, restore gives it back; same secret twice → same token; `PIN 1234`, `kode OTP 998877`, `no. rek 1234567890`, card `4111 1111 1111 1111`, `sk-abc…`, `ghp_…`, JWT, a lone 16-digit NIK are redacted; `pesanan 1234567812345678` (fails Luhn, keyword-less) and phone `0812-3456-7890` and an email are not; `spoken` turns tokens into `(lihat di layar HP)`.
- [ ] Implement; `cargo test -p sora-core --lib redact` passes; commit.

### Task 2: `catatan` knows folders
**Files:** `core/src/memos.rs`.
- [ ] Tests (mock `Memos` Http): `list` lines carry `folder: "Kerja/Proyek"`; `list {folder:"kerja"}` gives its notes and sub-folders; `folders` gives paths with counts; `add {folder:"Ide/Baru"}` creates both folders (reported in `created_folders`) and puts the note in `Baru`; `move` a note to `""` clears `in`; `folder_rename`, `folder_delete` (children up, folder gone); two notes titled `Rapat` → `show {id:"rapat"}` errors listing both paths and says to ask the user; edits keep `in`.
- [ ] Implement with the actions and arguments the spec names (`folder`, `name`); update `spec()` description. `cargo test -p sora-core --lib memos` passes; commit.

### Task 3: the agent uses the vault and the clarifying rule
**Files:** `core/src/agent.rs`.
- [ ] Tests (scripted LLM via mocked Http): a `catatan show` result with `sandi: rahasia123` reaches the next LLM request as a placeholder; the final `Event::Reply` shows `rahasia123`; `ask` returns the spoken form; a following `catatan append` whose args contain the placeholder saves the real value; a `cari_web` call with the placeholder keeps it; `reset` clears the vault.
- [ ] `Agent { vault: Vault }`: redact `catatan` tool results; `restore_json` args for allowlisted tools before `run_tools`; `Event::Reply(vault.restore(..))`; `interim`/return use `vault.spoken(..)`; `reset()` clears it. System prompt: one notes rule (do the reasonable thing, say what was done; ask one short question only on several matches or an unclear delete target; placeholders `⟦rahasia-N⟧` are the user's secrets, use them as-is). Gating table: new write actions stay held while tainted.
- [ ] `cargo test -p sora-core --lib` passes; commit.
