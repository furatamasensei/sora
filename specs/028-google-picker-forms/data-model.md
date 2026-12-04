# Data model

- **FileRecord** (existing, per account): `name`, `url`, `tool` (`docs` | `sheets` | `drive` | `forms`), `created_at`, `origin` (`sora` | `link` | `picked`), `used_at`. A picked file's `tool` follows its MIME type: document → docs, spreadsheet → sheets, form → forms, anything else → drive.
- **PickerSession** (server cache, 5 min): `nonce` → `sub`. Used once.
- **FormItem** (request schema): `type` (`short` | `paragraph` | `choice` | `checkbox` | `dropdown` | `scale` | `date`), `title`, `options` (choice/checkbox/dropdown), `low`/`high` (scale, default 1–5), `required` (bool), `answer` (quiz: the correct option(s) or text), `points` (quiz).
- **FormEdit** ops: `{op: "add", index?, item}`, `{op: "update", index, item}`, `{op: "delete", index}`, `{op: "move", from, to}`, `{op: "info", title?, description?}`.
- **FormSummary** (read): `title`, `description`, `quiz`, `url` (responder), `edit_url`, `items[{index, title, type, options}]`, `responses` count, `answers[{question, values[]}]`, `scores` (quiz).
