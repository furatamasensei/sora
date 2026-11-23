# Folder colour and star

**Intent:** users tell folders apart at a glance (colour) and keep the ones they use most at the front (star).

**Design (approved):**
- The hold menu of a folder gains `Warna…` and `Bintangi` / `Lepas bintang`.
- Colour: a sheet with the app's tag palette (`tagPalette`, 8 colours) plus `Bawaan` (none). It colours the folder icon
  and a light tint on its card. Stored as `color: "#RRGGBB"` on the folder entry; the server accepts a `color` string.
- Star: the existing `pinned` flag. Starred folders come first (then by name) and show a star on the card.
- Neither changes `updated`.

**Approaches:** a new `starred` key was set aside: `pinned` already means "keep at the front", needs no server change,
and only folders show it as a star. Colour as a palette key (`"red"`) was set aside for the hex the to-do tags already
store, so both share `tagColor`.

**Non-goals:** colours or stars on notes; custom colours.
