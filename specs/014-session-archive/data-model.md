# Data Model: Session archive and delete

## StoredSession (server map value)

| Field | Type | Rules |
| --- | --- | --- |
| started | u64 | required |
| updated | u64 | optional; defaults to started |
| device | string | required |
| title | string | optional, at most 120 chars |
| turns | array | required; each turn has exactly role (user/assistant) and text |
| archived | bool | optional; true hides it from the drawer |

## SessionSummary (app)

| Field | Type | Rules |
| --- | --- | --- |
| id | string | map key |
| title | string | stored title else first user turn, trimmed to 60 |
| updated | int | updated else started |
| device | string | stored device |
| archived | bool | stored `archived == true` |

State transition: active (absent/false) ⇄ archived (true) via PUT of the whole object; delete via `{id: null}`.
