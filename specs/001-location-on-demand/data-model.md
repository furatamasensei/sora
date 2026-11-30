# Data model: Location on demand

## Fix (in memory, per device)
- `lat`, `lon`: f64
- `at`: when it was taken (monotonic)
- Fresh while `now - at < 10 min`; a newer fix replaces it.

## Town (in memory, per device)
- `name`: string, from reverse geocoding of a Fix
- Belongs to one Fix; dropped when the Fix is replaced; absent when the lookup failed.

## Transitions
none → (a feature needs the position) → fetch → Fix stored (+ Town looked up once)
Fix stale + a feature needs the position → fetch again; on failure the stale Fix stays for the prompt only.
