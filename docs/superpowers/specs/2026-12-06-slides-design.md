# Presentasi: Sora menyusun deck sendiri

Design (2026-12-06). App: sora. Server: sorarin.

## Intent

The owner asks Sora for a presentation ("buatkan deck 8 slide soal ..."). Sora writes the content **and** the
arrangement itself - no template, no theme gallery - so every deck is its own work. The result is a Google Slides
file in the Sora folder, and its slides show up in the chat reply and in Library, under a new **Presentasi** tab
next to **Gambar**.

## What it is not (v1)

- Not a slide editor: no updating a slide after the deck is made. The owner edits in Google Slides, or asks for a
  new deck.
- Not PPTX/PDF export, speaker notes, transitions, animations, charts or tables inside the deck.
- Not a template, theme picker or brand kit.
- Not reading decks the owner made outside Sora (only the ones Sora created, as with Docs today).

## Approaches considered

1. **Slides as the only source; app shows thumbnails.** Google Slides holds the deck; the server fetches each
   page's thumbnail right after composing it and stores the PNGs as the account's attachments. Chat and Library
   draw pictures. **Chosen:** one source of truth, the file stays editable and shareable, and the app reuses the
   image pipeline it already has (`GET /attachments/{id}`, cached bytes, the Library viewer).
2. **App renders the deck data itself.** Looks sharpest at any zoom, but it is a second layout engine that must
   agree with the Slides one - the duplicate logic specs/035 and constitution IV exist to prevent - and its output
   still could not be edited or shared as a Google file.
3. **Embed the Google Slides viewer in a WebView.** Needs the file shared publicly or a Google login inside a
   WebView; rejected on privacy and reliability.

## How

### The deck the model writes

`slides_create` (a write tool inside `rencana`, like `docs_create`) takes:

```
{ "title": "...", "slides": [ { "background": "#RRGGBB", "elements": [ ... ] } ] }
```

Every element carries `x, y, w, h` as fractions of the 16:9 page (0..1), so the model places things by proportion
and the server never guesses pixels:

| kind | fields |
|------|--------|
| `text` | `text` (a newline starts a new paragraph), `size` pt, `bold`, `italic`, `font`, `align` left/center/right, `color`, `bullets`, `line_spacing` |
| `box` | `fill`, `line`, `width`, `round` (rounded corners) |
| `line` | `x1, y1, x2, y2`, `color`, `width` |
| `image` | `source: "att:<id>"` (a picture `buat_gambar` made), plus x/y/w/h |

Limits so one call cannot run away: at most 30 slides, 14 elements per slide, 1200 characters per text element.
Colours are hex; `font` is optional and falls back to the Slides default.

The tool description carries the composition rules (one idea per slide, at most 6 bullets, margins kept,
contrast, type scale) - the model's taste is what makes the deck unique, so the rules are guidance, not a layout
engine.

### Server

- `integrations::TOOLS` gains `("slides", "https://www.googleapis.com/auth/drive.file")` - the same scope Docs,
  Drive and Forms already use, so an account that holds it installs Slides without a new consent screen.
- `Sorarin` gains `slides_api`, default `https://slides.googleapis.com/v1` (env override, like the others).
- `Google`: `create_presentation` (Drive files.create with `application/vnd.google-apps.presentation` in the Sora
  folder), `batch_slides` (one `presentations.batchUpdate` for the whole deck: create the slides, delete the
  default one, then createShape / insertText / updateTextStyle / createImage / updatePageProperties per element),
  `slide_ids`, and `thumbnail` (`pages/{id}/thumbnail?mimeType=PNG&thumbnailProperties.thumbnailSize=LARGE`,
  fetched at once because the URL expires).
- After composing, the server stores every page's PNG as an attachment (`source: "presentasi"`) and appends a row
  to a new `presentation` table (sealed JSON per account, like `note`): `{id, title, url, slides: [attachment ids],
  created}`. It joins the account's other tables in account deletion.
- `slides_read` returns each slide's text so Sora can answer questions about a deck she made.
- `GET /library?kind=presentation` pages that document newest first (`items: [{id, title, url, slide ids,
  created}]`); `kind=image` keeps today's behaviour. The old `/library` call without `kind` stays an alias for
  images.
- The tool result is `{id, title, url, slides: [attachment ids]}`.

### App

- Chat: one new OpenUI component, `Deck(title, images[], url?)` - a 16:9 cover, the title, "N slide", a tap that
  opens the in-app viewer, and an "Open in Google Slides" action when `url` is present. The chat prompt gains one
  rule: after `slides_create`, draw exactly one `Deck` from the ids in the tool result.
- Library: two tabs, **Presentasi** (default) and **Gambar**. Presentasi is a two-column grid of covers, no
  captions; a cover opens the slide viewer - a `PageView` of the page images, pinch to zoom, Share, and Open in
  Google Slides. Gambar is today's page unchanged.
- The viewer is one widget used by both chat and Library.
- Four app languages, empty state and failure line in each, as the other pages do.

## Decisions

- Thumbnails, not a second renderer (approach 1).
- Write tool inside `rencana`, so the owner sees the deck's title and outline and confirms before anything is
  created.
- No update tool in v1; a second draft is a second deck.
- Presentasi is the first tab: it is what the owner asked for, and the pictures tab keeps its grid one tap away.
- Images in a deck come only from attachments Sora already has (`att:`), never from an arbitrary URL.

## Constraints

- A presentation's page size cannot be changed through the API; Google's 16:9 default is assumed.
- The Slides scope is installed per account; without the Slides integration the tool is refused plainly, as the
  other Google tools are today.
- Thumbnail URLs expire minutes after they are issued: they are fetched in the same turn the deck is made.
- A deck's pages are pictures here; text inside them is read back with `slides_read`, not from the PNGs.
- Server tests cover the layout arithmetic (fraction to EMU), the limits, and the library kind; app tests cover
  the `Deck` block and the two-tab Library.

## Settled after the builder's review

- **Image bytes:** each `att:` picture is uploaded as a temporary file in the Sora folder, `createImage` points at
  its Drive download link (Google copies the pixels into the deck as the owner), and the temporary file is deleted
  as soon as the batch succeeds or fails. No attachment endpoint becomes public.
- **Deck index:** the new `presentation` table above; `GET /library?kind=presentation` pages it on its stored
  `created` column. Not the sealed grant, which every install would rewrite.
- **Installing:** v1 ships the Integrations tile for `slides` (four languages, icon asset, the `googleTools` sets in
  the plan card and chat, the scope map in the app repository), like every other Google tool.
- **Quota and room:** thumbnails do not count as drawn pictures (`usage.images` stays for `buat_gambar`). A deck is
  at most 30 slides; the account keeps the newest 50 decks in Library, older ones leave Library while their Google
  file stays in the folder.
- **Half a deck:** if composing, fetching thumbnails or storing fails, the server deletes the presentation it made,
  its grant record, the temporary image files and any thumbnails already stored, and the tool answers with the
  error. A deck in Library always has all of its pages.

## Left to the builder

Naming of the Rust functions and Flutter files, the exact composition rules text, the empty-state wording, and the
visual of the `Deck` card.