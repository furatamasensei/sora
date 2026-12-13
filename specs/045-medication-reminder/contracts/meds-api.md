# Contract: /meds

Auth: session or paired device, as `/finance`.

## GET /meds
200 → the document (`{id: Medicine, "_prefs": Prefs}`), `{}` when none. Server-only `gcal` ids are stripped.

## PUT /meds
Body: `{id: Medicine | null, "_prefs"?: Prefs}` merged at top level; `null` deletes.
- 400 `invalid_meds` when any value fails the data-model rules.
- After saving, when `_prefs.gcal` is true (or just turned off) the server pushes/removes the dose-slot recurring events; a Google failure never fails the save.
- 200 → the merged document.

Writes from Sora's tool emit `activity.meds`; the app maps it to `changed: meds` and refetches.
