# Research: Lampiran disimpan di R2

> **Revised 2026-12-02:** R2 S3 keys can only be created in the Cloudflare dashboard (API token creation is not
> available to OAuth logins: 9109). The server reaches R2 through the `sorarin-web` Worker's bucket binding instead:
> `GET/PUT/DELETE https://api.sorarin.app/_files/attachments/<id>` with header `x-files-secret` (constant-time check,
> `attachments/` prefix only). Env on the server: `FILES_URL`, `FILES_SECRET`; Worker secret `FILES_SECRET`.
> rusty-s3 is no longer used.


## R2 client
- Decision: re-add `R2Store` from `git show 35eb4c3:server/src/store.rs` (rusty-s3 presigned URLs sent with the
  shared reqwest client), keeping get/put/delete; `Content-Length` on PUT (the 411 fix from 35eb4c3).
- Rationale: ran in production for pairing records before the Postgres move; no TLS dependency of its own.
- Alternatives: aws-sdk-s3 (large, pulls its own HTTP/TLS stack); app-side presigned uploads (rejected in the gallery design: two-step flow, keys logic in the app).

## Object key
- Decision: `attachments/<id>` (the existing random 128-bit id).
- Rationale: ownership is enforced by the Postgres row (`sub`); the key carries no account identifier.

## Write/delete ordering
- Upload: PUT object, then INSERT row; if INSERT fails, DELETE the object (best effort). No row ever points at a missing object.
- Delete: DELETE the row (scoped by `sub`), then DELETE the object; an R2 failure leaves an orphan object (logged), never a broken row.
- Download: row first (ownership), then GET object; a row whose `blob` is still set is served from Postgres (legacy, until moved).

## Legacy move
- Decision: at startup, a background task lists rows with `blob IS NOT NULL`, PUTs each object, then sets `blob = NULL`
  for that id; logs moved/failed counts. Re-running is safe (a moved row has `blob NULL`; a re-PUT overwrites the same bytes).
- Rationale: no manual operator step and no direct DB access needed; runs on the next deploy.

## Missing R2 config
- Decision: without `R2_*` the server still starts; `/attachments` answers 503 with the plain message, the move is skipped, and the startup log says so.
- Rationale: R2 is mandatory for files, but a missing secret must not take the rest of the API down; no file is ever written to Postgres again.

## Prices (live, 2026-12-02)
- R2 Standard: 10 GB-month free, then $0.015/GB-month; Class A $4.50/M, Class B $0.36/M; egress free.
- Neon Launch storage: $0.35/GB-month (1 GB free per project on Free).
