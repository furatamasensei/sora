# Research: Library Documents

## Source of the list
- **Decision**: read the account's Google grant `files` map and keep `origin == "sora"` with tool in
  sheets, docs, slides, forms.
- **Rationale**: every create already records its file there right after Google returns it
  (`integrations::record`), files are never removed, and reading it needs no Google call, so the list works offline
  from Google and after a disconnect.
- **Alternatives**: a Drive API query for the Sora folder (needs a live token, misses files moved out of the folder,
  costs a call per page); a new store written on create (duplicates the grant record).

## Paging
- **Decision**: newest first by `created_at`; cursor = the last item's `created_at` (`before` exclusive), like the
  pictures and decks pages; ties broken by id so a page never repeats or skips a file.
- **Alternatives**: offset paging (shifts when a new file arrives while scrolling).

## Opening a file
- **Decision**: push the existing `ViewerPage` route with a `ViewerFile(tool, id, name, url)`; `ViewerPanel` shows
  the sheet viewer for `sheets` and the header with open-in-Google for others.
- **Alternatives**: launch Google directly (owner chose the in-app viewer).

## Refresh after chat
- **Decision**: `LibraryRepository.followSora` already watches chat tool events; add `sheets_create`, `docs_create`,
  `slides_create`, `forms_create` (in `[activity]`/change steps) to refresh the documents page.
