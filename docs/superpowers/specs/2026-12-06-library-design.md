# Library: the pictures Sora drew

Short design (2026-12-06). App: sora. Server: sorarin.

## Intent

A new drawer page, Library, holding the pictures Sora drew for the owner: a two-column grid, no captions, tap to see
one whole, pinch to zoom, swipe between them, save to the phone's gallery or share. Why: today a picture lives only
inside the reply that made it; the owner has no place to find it again.

## What it is not

- Not every image the account uploaded (note images, receipts): only the ones Sora drew.
- Not editing, deleting or favouriting a picture.
- Not a cloud album shared with anyone: the pictures stay the account's, as attachments already are.

## How

- Server: `attachments.source` = `'gambar'` for a drawn picture (uploaded files keep null); `GET /library`
  lists the account's drawn pictures newest first, a page at a time (`items`, `next_cursor`).
- App: `LibraryRepository` reads the pages; `LibraryPage` draws a 2-column grid (gap 8, radius 12) from `Paged`,
  the bytes through `NotesRepository.image('att:<id>')` (already cached per run); `LibraryViewer` is a black
  full-screen `PageView` with `InteractiveViewer` per picture, an app bar with Save (`gal`) and Share
  (`share_plus`).
- Drawer row "Library" after Finance; route `/library`; label in the four app languages.
- The page opens from a prefetched first page (sign-in warms it), so there is no spinner; empty and failed states only.
- The chat's picture preview carries the same save and share (`core/image_actions.dart`), and a reply that draws a
  picture has no read-aloud button.

## Decisions

- Download goes to the phone's gallery (`gal`), the owner's pick over "share to Files".
- Share sends the bytes as a temporary JPEG file, so every target app accepts it.
- The grid has no captions or filenames, per the owner.

## Constraints

- Two new dependencies, both native: a build (not a hot reload) is needed to see the page.
- Android: `WRITE_EXTERNAL_STORAGE` up to API 29 only; newer Androids ask for nothing.
- The page is account-only through the same bearer token and `GET /attachments/{id}`.
