# Data Model: Memory

## Server — `memories` (Postgres)

| Column | Type | Notes |
|---|---|---|
| `sub` | text, primary key | the account (Google sub) |
| `blob` | bytea, not null | the sealed JSON document (`accounts::seal`) |
| `updated_at` | bigint, not null | Unix seconds of the last save |

Document shape:

```json
{
  "f1795000000_1234": {"text": "namanya Donny, dipanggil Don", "created": 1795000000},
  "f1795000100_5678": {"text": "suka kopi tanpa gula", "created": 1795000100}
}
```

Validation (`accounts::memory_ok`): id `[A-Za-z0-9_-]{1,64}`; value `{text, created}` with `text` 1..=300 trimmed
characters, `created` a non-negative integer, no other keys; `null` deletes.

## Server — `settings` (existing)

The custom instructions and the switch are top-level keys of the existing sealed settings document:

| Key | Type | Default |
|---|---|---|
| `about` | string (max 1500 from the app) | `""` |
| `style` | string (max 1500 from the app) | `""` |
| `remember` | bool | `true` |

## Wire — `/prefs` (read view)

```json
{"about": "", "style": "", "remember": true, "facts": {"<id>": {"text": "...", "created": 0}}}
```

## Core — `memory::Context`

| Field | Type | Notes |
|---|---|---|
| `about` | `String` | trimmed; empty = no effect |
| `style` | `String` | trimmed; empty = no effect |
| `remember` | `bool` | default `true` |
| `facts` | `Vec<Fact>` | `Fact { id, text, created }` |

Prompt rendering: instructions first (`Tentang pengguna…`, `Cara menjawab…`), then the facts newest first with their
ids, at most `MAX_FACTS = 100` and `MAX_CHARS = 2000`.

## App — `MemoryFact`, `MemoryPrefs`

`MemoryFact { id, text, created }`, `MemoryPrefs { about, style, remember }`. The repository keeps one snapshot of each
for the first frame, refreshed from `/prefs`; deletes and saves update it locally.