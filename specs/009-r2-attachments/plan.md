# Implementation Plan: Lampiran disimpan di R2

> **Revised 2026-12-02:** R2 S3 keys can only be created in the Cloudflare dashboard (API token creation is not
> available to OAuth logins: 9109). The server reaches R2 through the `sorarin-web` Worker's bucket binding instead:
> `GET/PUT/DELETE https://api.sorarin.app/_files/attachments/<id>` with header `x-files-secret` (constant-time check,
> `attachments/` prefix only). Env on the server: `FILES_URL`, `FILES_SECRET`; Worker secret `FILES_SECRET`.
> rusty-s3 is no longer used.


**Branch**: `009-r2-attachments` | **Date**: 2026-12-02 | **Spec**: [spec.md](spec.md)

## Summary

Attachment bytes move from the Postgres `attachments.blob` column to Cloudflare R2. The server keeps sealing them
(`settings::seal`) and stays the only R2 client; `/attachments` routes and the app do not change. Postgres keeps the
record (blob becomes NULL). At startup the server moves legacy rows to R2, one at a time, idempotently.
The R2 client is the one this repo already had and proved in production (`R2Store`, rusty-s3 presigned requests,
`git show 35eb4c3:server/src/store.rs`), trimmed to get/put/delete.

## Technical Context

**Language/Version**: Rust (workspace stable), server crate only
**Primary Dependencies**: axum 0.8, tokio-postgres, reqwest (rustls), rusty-s3 (re-added; SigV4 signing only, no TLS stack)
**Storage**: Postgres (Neon) for records; Cloudflare R2 bucket for sealed attachment objects
**Testing**: `cargo test -p sorarin-server` against a Postgres schema per test (existing harness) with an in-memory store; one `#[ignore]` live R2 round trip
**Target Platform**: Azure Container Apps (Linux), image built by `.github/workflows/server.yml`
**Project Type**: web service (server only; app, core, firmware untouched)
**Performance Goals**: upload/download of a 2 MB file within 1 s of today's time (SC-003)
**Constraints**: 10 MB per file (unchanged); R2 keys only in server env; no openssl/native-tls (workspace-hack)
**Scale/Scope**: early product: tens of accounts, few legacy attachments

## Constitution Check

- I Evidence: the empty bucket and the bytea storage are verified in code (`attachments.rs`, `001_init.sql`) and in the 2026-11-22 design note. PASS
- II Smallest change: reuses the old R2Store and existing seal; no app/core change; one ALTER in the schema file. PASS
- III Privacy: objects stay AES-256-GCM sealed; keys server-only; object keys carry no account id. PASS
- IV One codebase: server-only; the wire format of `/attachments` is unchanged. PASS
- V Plain Indonesian: R2 failures answer with the existing `store_down` plain message. PASS
- Cost constraint: R2 storage $0.015/GB past 10 GB free vs Neon $0.35/GB (live prices 2026-12-02). PASS

No principle bent. Post-design re-check: unchanged.

## Project Structure

### Documentation (this feature)

```text
specs/009-r2-attachments/
├── plan.md, research.md, data-model.md, quickstart.md
├── contracts/attachments.md
└── checklists/requirements.md
```

### Source Code (repository root)

```text
server/
├── Cargo.toml                 # + rusty-s3
├── migrations/001_init.sql    # attachments.blob nullable (idempotent ALTER)
└── src/
    ├── r2.rs                  # Store trait (get/put/delete), R2Store, MemStore (tests)
    ├── attachments.rs         # upload/download/remove via Store; legacy blob read; startup move
    ├── db.rs                  # attachment queries without blob; legacy list/clear
    └── main.rs                # R2_* env → Shared.files; spawn the move at startup
workspace-hack/                # cargo hakari generate
.github/workflows/server.yml   # unchanged (tests use MemStore)
```

**Structure Decision**: one new server module `r2.rs`; everything else edits existing files.

## Complexity Tracking

None.
