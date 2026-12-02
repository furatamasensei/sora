# Tasks: Lampiran disimpan di R2

**Input**: `specs/009-r2-attachments/` (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)
**Tests**: included (constitution II: new non-trivial logic leaves a test; TDD per project rules)

## Phase 1: Setup

- [X] T001 Add `rusty-s3` to `server/Cargo.toml`, run `cargo hakari generate`, check `cargo tree -i openssl-sys --target aarch64-linux-android` in `app/native/hub` matches nothing

## Phase 2: Foundational

- [X] T002 Create `server/src/r2.rs`: `Store` trait (get/put/delete), `R2Store` restored from `git show 35eb4c3:server/src/store.rs` (PUT sends Content-Length; GET 404 → `Ok(None)`; DELETE 404 is ok), `MemStore` for tests, `#[ignore]` live `r2_round_trip`
- [X] T003 Make `attachments.blob` nullable per data-model.md `attachments.blob` (idempotent `ALTER TABLE ... DROP NOT NULL`) in `server/migrations/001_init.sql`
- [X] T004 Wire `Shared.files: Option<Arc<dyn Store>>` from `R2_ACCOUNT_ID`/`R2_ACCESS_KEY_ID`/`R2_SECRET_ACCESS_KEY`/`R2_BUCKET` in `server/src/main.rs` (absent → None, logged); test state uses `MemStore`

## Phase 3: User Story 1 - Lampiran baru di R2 (P1) 🎯 MVP

**Independent test**: upload → download identical; the row's `blob` is NULL; the object `attachments/<id>` is sealed; another account gets 404; delete removes row and object.

- [X] T005 [US1] Failing tests in `server/src/main.rs` tests: round trip stores the object (data-model.md `R2 object.Key`) and leaves `attachments.blob` NULL; object bytes are not the plaintext; delete removes the object; no store configured → 503
- [X] T006 [US1] `db.rs`: `put_attachment` without blob; `attachment` returns `(name, mime, Option<blob>)` per data-model.md `attachments.blob`
- [X] T007 [US1] `attachments.rs`: upload = seal → PUT object → INSERT (DELETE object if INSERT fails); download = row → legacy blob or GET object; remove = DELETE row → DELETE object (failure logged); `Shared.files` None → 503 via `store_down`

## Phase 4: User Story 2 - Lampiran lama dipindah (P2)

**Independent test**: a legacy row (blob set) downloads; after the move it has `blob NULL`, the object exists, the download is identical; a second run changes nothing.

- [X] T008 [US2] Failing test in `server/src/main.rs` tests: legacy row → `move_legacy` → object present, `attachments.blob` NULL (data-model.md states), identical download; rerun reports 0 moved
- [X] T009 [US2] `db.rs`: list ids with `blob IS NOT NULL` + read one blob; `clear_blob(id)`
- [X] T010 [US2] `attachments.rs`: `move_legacy(&Shared) -> (moved, failed)` (PUT then clear, one row at a time; a failed PUT leaves the row untouched); spawn it at startup in `server/src/main.rs` and log the counts

## Phase 5: Polish

- [X] T011 [P] Update the module doc of `server/src/attachments.rs` and `docs/superpowers/specs/2026-11-22-todo-attachments-design.md` (storage now R2)
- [X] T012 Run `cargo test -p sorarin-server` (attachments tests), `cargo clippy -p sorarin-server`, and the no-`Dirty` second run

## Dependencies

T001 → T002 → T004; T003 independent. US1 (T005–T007) needs T002–T004. US2 (T008–T010) needs US1's db/attachments changes. Polish last.

## Parallel

T003 alongside T002. T011 alongside T012 prep.

## Strategy

MVP = Phase 1–3 (no new file ever reaches Postgres). Then US2 to empty the legacy blobs. Deploy only after the owner sets the `R2_*` secrets (quickstart.md).
