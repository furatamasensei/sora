# Data model: Lampiran disimpan di R2

## attachments (Postgres, existing table)

| column | type | change |
|---|---|---|
| id | text PK | — (also the R2 object name) |
| sub | text | — (owner) |
| name, mime, size, created_at | — | — |
| blob | bytea | NOT NULL dropped: NULL = bytes are in R2; non-NULL = legacy row not moved yet |

Migration (idempotent, in `001_init.sql`): `ALTER TABLE attachments ALTER COLUMN blob DROP NOT NULL;`

## R2 object

- Key: `attachments/<id>`
- Body: `settings::seal(SETTINGS_KEY, file bytes)` (AES-256-GCM, same as today's blob)

## States of one attachment

legacy (blob set, no object) → moved (object written) → cleared (blob NULL). New uploads start at cleared.
