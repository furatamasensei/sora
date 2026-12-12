# Data Model: Library Documents

## Document (read model, no new storage)
Derived from the grant's `FileRecord` keyed by Google file id.

| Field | Source | Notes |
|-------|--------|-------|
| id | map key | Google file id |
| tool | `FileRecord.tool` | `sheets` \| `docs` \| `slides` \| `forms` |
| name | `FileRecord.name` | |
| url | `FileRecord.url` | opens in Google |
| created | `FileRecord.created_at` | Unix seconds; sort key, newest first |

Rules: only `origin == "sora"`; other tools (`drive` attachments saved by Sora) and `link` files are excluded.
