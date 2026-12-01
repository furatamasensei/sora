# Quickstart: validate R2 attachments

## Local
1. `cargo test -p sorarin-server attachments` — upload/download/delete round trip on the in-memory store; Postgres row
   has `blob NULL`; another account gets 404; a legacy row (blob set) downloads, then the move clears it.
2. Live R2 (credentials in env): `cargo test -p sorarin-server r2_round_trip -- --ignored`.
3. `cargo tree -i openssl-sys --target aarch64-linux-android` in `app/native/hub` matches nothing (after `cargo hakari generate`).

## Production
1. Owner provides an R2 API token (Object Read & Write on the bucket) → set the four `R2_*` secrets on `sorarin-api`
   **before** deploying the new image.
2. Deploy (merge → `server.yml`). Startup log: `attachments: moved N, failed 0`.
3. Phone: attach a file to a to-do, reopen it (identical); the R2 bucket shows `attachments/<id>`; an old attachment still opens.
