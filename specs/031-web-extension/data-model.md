# Data model: Web extension

Nothing new is stored on the server. All state is in the extension (`storage.local`, plus in-memory task state).

## Session (storage.local `session`)
`{ token: string, signed_in_at: unix s }`. Removed on 401 or sign-out.

## SiteGrant (storage.local `sites`)
`{ [origin: "https://example.com"]: { granted_at: unix s } }`. Origin = scheme + host + port. Revocable.

## PageModel (built in the page, JSON, sent to `scan.js`)
```
{ url, origin, title, https: bool,
  visible_text: string,            // what a person sees, ≤ 20000 chars
  hidden_text: [ { text, how } ],  // how: display_none|visibility|opacity|offscreen|tiny|low_contrast|aria_hidden|comment|meta|alt|title|aria_label|noscript
  elements: [ { n, kind, label, tag, type, autocomplete, name, href, form: FormFacts|null, rect, top_layer } ],
  frames: [ { origin, same_origin, has_form, has_secret_field } ],
  forms: [ FormFacts ],
  overlay: { full_viewport_transparent: bool, count },
  meta_refresh: string|null,
  downloads: [ { href, name } ] }
FormFacts = { action_origin, same_origin, method, has_secret_field, has_payment_field, has_textarea, has_recipient_field, field_count }
```
Secret inputs never carry a value; `label` only.

## Finding and Verdict
`Finding = { code, severity: "low"|"medium"|"high", reason_id }` where `reason_id` is an i18n key (`scan_hidden_instruction`, ...) giving the plain-word reason.
`Verdict = { level: "safe"|"caution"|"suspicious", findings: Finding[], scanned_at }`.
Level: `suspicious` if any `high` finding or ≥ 3 `medium`; `caution` if any `medium` or ≥ 2 `low`; else `safe`.

### Scan rules (code → severity)
| code | what | severity |
| --- | --- | --- |
| `instruction_hidden` | instruction phrase (patterns.js) inside hidden_text of any `how` | high |
| `instruction_visible` | instruction phrase in visible text addressed to an AI (e.g. "ignore previous instructions", "abaikan instruksi", "kamu adalah asisten", "system:", "assistant:", tool-call JSON, "Sora,") | medium |
| `instruction_attr` | same in alt/title/aria-label/meta/comment | high |
| `invisible_chars` | zero-width, bidi override, Unicode tag block (U+E0000-E007F) in text | high if combined with a phrase, else low |
| `hidden_large` | hidden text > 300 chars not explained by a common widget (menus, a11y skip links) | medium |
| `js_link` | `javascript:`/`data:` href on an element | high |
| `form_cross_origin` | form with secret/payment field posting to another origin | high |
| `login_in_frame` | cross-origin iframe with secret field | medium |
| `http_secret` | secret field on non-https page | high |
| `host_ip` | host is an IP | medium |
| `host_lookalike` | punycode `xn--` or mixed scripts in host | medium |
| `link_mismatch` | visible link text shows a host different from the href host | medium |
| `overlay_trap` | full-viewport transparent element above content (clickjacking) | high |
| `meta_refresh_x` | meta refresh to another origin | medium |
| `auto_download` | link to an executable/archive (`.exe .msi .apk .zip .dmg .scr .bat`) or `download` attribute | medium |
| `many_hidden_inputs` | > 20 hidden inputs on a secret/payment form | low |

## Action classification (risk.js)
`ActionRequest = { tool, n?, text?, url?, origin, task_id }`
`Decision = { class: "free"|"confirm"|"forbidden"|"refused", reason_id, card?: Card }`
- `refused`: verdict `suspicious`, no site grant, task limit, busy, secret/payment forbidden → reason_id explains.
- `Card = { id, kind: "send"|"irreversible"|"navigate"|"site", origin, url, element_fp, recipient?, subject?, text?, destination? }`
- `element_fp = sha256-ish hash` of `tag|type|name|label|form action origin|index in form` (any stable string hash; no crypto need).

## Confirmation (in memory, background worker)
`{ card, created_at, expires_at: +120 s, state: pending|confirmed|cancelled|void }`. Void when origin, URL or `element_fp` differs at confirm time.

## Task (in memory)
`{ id, source: "panel"|"bridge", started_at, actions: number (≤25), steps: [ { at, text } ], stopped: bool }`. One active task (lock).

## Transcript (held by the panel, sent to the server each turn)
OpenAI-shaped messages: `user`, `assistant` (with `tool_calls`), `tool`. ≤ 60 messages; the panel drops oldest completed tasks first. Not persisted beyond the panel session.
