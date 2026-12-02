# Quickstart: validate R2 attachments

> **Revised 2026-12-02:** R2 S3 keys can only be created in the Cloudflare dashboard (API token creation is not
> available to OAuth logins: 9109). The server reaches R2 through the `sorarin-web` Worker's bucket binding instead:
> `GET/PUT/DELETE https://api.sorarin.app/_files/attachments/<id>` with header `x-files-secret` (constant-time check,
> `attachments/` prefix only). Env on the server: `FILES_URL`, `FILES_SECRET`; Worker secret `FILES_SECRET`.
> rusty-s3 is no longer used.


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
