# Research: paging the long lists

## Why new routes instead of changing the old shapes

`GET /sessions` answers one map `{id: talk}` with every turn of every talk; the Rust core (`core/src/sessions.rs`)
reads it whole to find an earlier talk and to push the stale ones out, and installed apps do the same. Changing that
shape would break them. A new route with a summary shape (`{id, title, updated, device, archived}`) and one talk's
turns is safe for both: the core never calls it, and the app only grows into it.

## Cursor shape

Each page is a keyset position, not an offset: `updated|id` for the talk list and `at|id` for runs, both sorted
descending. A talk saved while the user scrolls sorts above the last row read, so the next page neither repeats it
nor skips a row. For one talk's turns the order never changes inside the list, so the cursor is the count of turns
read from the newest end; it stays stable under a new turn appended by the hub (new turns are newer than the cursor).

## Page sizes

30 rows on the server (clamped 1..100), 40 turns in the chat, 40 rows for a done to-do card. A page must be small
enough that a slow phone lays it out inside a frame, and large enough that a fast scroll does not ask constantly.

## Client paging versus server paging

The notes, the finance records and the to-dos are one sealed document per account that the core reads and writes
whole; the server has no row of its own to slice, and the pages filter, search and sum those records locally. Giving
them server pages would mean server-side filtering and totals — a different feature. They page on the client: the
list builds rows lazily, and a done list reveals a page of rows when asked (a card inside the page's own scroll
cannot page by scrolling).

## Chat history

The hub sends the whole talk in its `session` event because the model's memory is that same list. The page therefore
windows the display (newest 40, 40 more on scroll-up) instead of fetching again; the reverse list anchors the
visible bubbles by construction. `GET /sessions/{id}/page` is ready for a leaner open once the hub can load a window.

## Alternatives rejected

- `shrinkWrap: true` lists: they still lay out every child.
- A staggered-grid dependency for the notes masonry: one dependency for one screen, and the row grid keeps the card
  design.
- Offsets: an insert above the offset skips a row; keysets do not.
