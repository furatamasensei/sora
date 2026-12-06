# Presentations Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use `- [ ]`.

**Goal:** Sora composes a Google Slides deck from a free-form slide description, shows its pages in the chat and in a new Presentasi tab of Library.

**Architecture:** The model's deck JSON (fractions of a 16:9 page) is turned by one pure Rust module into Slides `batchUpdate` bodies; the server creates the file, lays it out in three batches, then fetches each page's PNG thumbnail and stores it as an account attachment. The app never renders a slide: it shows those PNGs, in the chat (new `Deck` OpenUI component) and in Library.

**Tech Stack:** Rust server (`sorarin`, axum/laravel crate, Postgres via `records`), Flutter app (`sora`), Google Slides + Drive REST v3.

**Spec:** `docs/superpowers/specs/2026-12-06-slides-design.md`, `specs/037-presentations/spec.md`

## Global Constraints

- Deck limits: at most 30 slides, 14 elements per slide, 1200 characters per text element.
- Page is 16:9: 9144000 x 5143500 EMU (10in x 5.625in). Model coordinates are fractions 0..1.
- Attachment bytes max 10 MB (`actions/attachments.rs`), MIME `image/png` already allowed.
- Google scope for slides: `https://www.googleapis.com/auth/drive.file`. No new scope.
- Thumbnails never count in `usage.images`.
- Library keeps the newest 50 decks per account; older decks are dropped from the index only.
- A failed deck leaves no file, no attachment row, no index row.
- Static checks only while implementing: `cargo check`/tests run once by the parent at the PR gate; subagents run `rtk tsc`/`flutter analyze` on touched files at most.
- Four app languages for every new string.

## File Structure

Server (`C:\Users\donny\dev\sorarin`):
- `server/src/services/deck.rs` (new): parse + validate the model's deck JSON, build the three `batchUpdate` bodies and the element ids.
- `server/src/services/google.rs`: Slides API calls (create, batch, slides text, thumbnails, delete a Drive file).
- `server/src/actions/integrations.rs`: `slides_create`, `slides_read`, deck index read/write/prune.
- `server/src/actions/records.rs`: `presentation` arms in `blob`/`set_blob`, `ACCOUNT_DELETES`.
- `server/src/models/presentation.rs` (new) + `models/mod.rs`.
- `server/database/migrations/2026_12_06_000003_presentation.rs` + `server/migrations/007_presentation.sql`.
- `server/src/services/tools/google.rs`: `slides_create` / `slides_read` specs, `ALL`, `label`, `FILE_TOOLS`, run arms.
- `server/src/services/tools/rich_ui.rs`: `Deck` component + rule + test name.
- `server/src/services/sorarin.rs`, `server/src/config/services.rs`, `server/src/services/overrides.rs`, `server/tests/common/mod.rs`: `slides_api`.
- `server/src/http/handlers/library.rs`: `kind`.
- `server/src/http/handlers/chat.rs` + `server/src/services/agent.rs`: activity and `is_google`.

App (`C:\Users\donny\dev\sora`):
- `app/lib/features/library/data/library_repository.dart`: `LibraryDeck`, `decks()`.
- `app/lib/features/library/view/library_page.dart`: two tabs.
- `app/lib/features/library/view/deck_viewer.dart` (new): shared deck viewer.
- `app/lib/features/library/view/library_viewer.dart`: unchanged (pictures).
- `app/lib/features/chat/openui/openui_view.dart`: `Deck` case.
- `app/lib/features/integrations/*`: id `slides` everywhere (scopes, label, logo, texts).
- `app/lib/l10n/app_en.arb`, `app_id.arb`, `app_ja.arb`, `app_pt.arb`.
- `app/assets/integrations/slides.png`.

---

### Task 1: The deck JSON becomes Slides requests

**Files:**
- Create: `server/src/services/deck.rs`
- Modify: `server/src/services/mod.rs` (add `pub mod deck;`)
- Test: inline `#[cfg(test)] mod tests` in `deck.rs`

**Interfaces:**
- Produces:
  - `pub struct Deck { pub title: String, pub slides: Vec<Slide> }`, `pub struct Slide { pub background: String, pub elements: Vec<Element> }`
  - `pub enum Element { Text(Text), Box(Box), Line(Line), Image(Image) }` with `x,y,w,h: f64` (0..1) for Text/Box/Image and `x1,y1,x2,y2` for Line.
  - `pub fn parse(value: &serde_json::Value) -> Result<Deck, String>`
  - `pub const PAGE_W: i64 = 9144000;` `pub const PAGE_H: i64 = 5143500;`
  - `pub fn emu(fraction: f64, span: i64) -> i64`
  - `pub fn frames(deck: &Deck) -> Result<[Vec<serde_json::Value>; 3], String>` — the three `requests` arrays (create slides + delete default, create shapes/images, insert text and styles), with element ids `e{slide}_{index}` and slide object ids left to Slides.

- [ ] **Step 1: Write the failing tests** — `parse` refuses 31 slides (`"terlalu banyak slide: 31, maks 30"`), refuses 15 elements, refuses a 1201-character text, refuses a text without `text`; `emu(0.5, PAGE_W) == 4572000`; `frames` for a 1-slide deck with one text returns 3 arrays whose second contains one `createShape` with `objectId == "e0_0"` and whose third contains one `insertText` for `e0_0`.
- [ ] **Step 2: Run `cargo test --lib services::deck` — expect FAIL (module missing).**
- [ ] **Step 3: Implement** `parse`, `emu`, `frames`. Colours are `#RRGGBB` only (refuse others, message `"warna harus #RRGGBB"`). A background defaults to `#FFFFFF`. `createShape` for `box` is `RECTANGLE` with `shapeProperties.shapeBackgroundFill.solidFill.color.rgbColor`; text is `TEXT_BOX` with `insertText` then `updateTextStyle` (bold/italic/font/color) and `updateParagraphStyle` (alignment); `line` is `createLine` with `LINE`; `image` is `createImage` with `url`.
- [ ] **Step 4: Run the tests — expect PASS.**
- [ ] **Step 5: Commit** — `feat(deck): turn a deck description into Slides requests`

---

### Task 2: The Slides calls

**Files:**
- Modify: `server/src/services/google.rs` (new methods near the docs ones)
- Modify: `server/src/services/sorarin.rs` (const `GOOGLE_SLIDES_API = "https://slides.googleapis.com/v1"`, field, init, `slides_api()` accessor)
- Modify: `server/src/config/services.rs` (`#[env("GOOGLE_SLIDES_API")] pub slides_api`), `server/src/services/overrides.rs` (`GoogleApis.slides`), `server/tests/common/mod.rs` (build it)

**Interfaces:**
- Produces on `Google`:
  - `pub async fn create_presentation(&self, token: &str, title: &str) -> Result<(String, String, String), String>` — returns `(id, title, url)` with url `https://docs.google.com/presentation/d/{id}/edit`.
  - `pub async fn batch_slides(&self, token: &str, id: &str, requests: &[Value]) -> Result<Value, String>` — `POST {slides_api}/presentations/{id}:batchUpdate`, returns the response body.
  - `pub async fn presentation_text(&self, token: &str, id: &str) -> Result<Vec<String>, String>` — per-slide text, joined runs.
  - `pub async fn page_thumbnails(&self, token: &str, id: &str) -> Result<Vec<(String, String)>, String>` — `(pageObjectId, contentUrl)`, `thumbnailSize=LARGE`, `mimeType=PNG`.
  - `pub async fn fetch_bytes(&self, token: &str, url: &str) -> Result<Vec<u8>, String>`
  - `pub async fn delete_file(&self, token: &str, id: &str) -> Result<(), String>` — Drive `DELETE {drive_api}/files/{id}`.
- Consumes: `self.call(...)`, `self.encode_param`.

- [ ] **Step 1: Implement the six methods** with the existing `call` helper; no new dependencies.
- [ ] **Step 2: Add `slides_api` through config → `Sorarin` → accessor → overrides → test harness**, mirroring `docs_api` exactly (`server/src/services/sorarin.rs:37,113,208`).
- [ ] **Step 3: Unit test** `slide_url`/`thumbnail_query` if either is factored out; otherwise leave to Task 6's integration test.
- [ ] **Step 4: Commit** — `feat(google): Slides calls`

---

### Task 3: The deck index

**Files:**
- Create: `server/src/models/presentation.rs`, `server/database/migrations/2026_12_06_000003_presentation.rs`, `server/migrations/007_presentation.sql`
- Modify: `server/src/models/mod.rs`, `server/src/actions/records.rs` (`blob`/`set_blob` arms, `ACCOUNT_DELETES` 28 → 29 with `"DELETE FROM presentations WHERE sub = $1"`)

**Interfaces:**
- Produces in `records`:
  - `pub async fn decks(sub: &str, before: Option<i64>, limit: i64) -> laravel::Result<Vec<serde_json::Value>>` — newest first, each `{id, title, url, slides: [ids], created}`.
  - `pub async fn deck_add(sub: &str, deck: serde_json::Value) -> laravel::Result<()>` — prepend, then keep the newest 50.
  - `pub async fn deck_remove_attachments(...)` — not needed: pruning rewrites the index only.
- Table `presentations (sub text primary key, blob bytea not null, updated_at bigint not null)`, migration idempotent like 006.

- [ ] **Step 1: Write the migration + model + arms.**
- [ ] **Step 2: Implement `decks` and `deck_add` on the sealed blob** (`JSON {"decks": [ ... ]}`, newest first, `deck_add` inserts at the front and truncates to 50).
- [ ] **Step 3: Test** in `server/tests/library_tests.rs`: `deck_add` twice then `decks(u1, None, 1)` returns the newer one with its slide ids, and `decks(u2, …)` is empty.
- [ ] **Step 4: Commit** — `feat(presentations): the deck index`

---

### Task 4: `slides_create` and `slides_read`

**Files:**
- Modify: `server/src/actions/integrations.rs`, `server/src/services/tools/google.rs`, `server/src/services/agent.rs`, `server/src/http/handlers/chat.rs`, `server/src/services/tools/rich_ui.rs`

**Interfaces:**
- Produces:
  - `pub async fn slides_create(sorarin: &Sorarin, google: &Google, sub: &str, args: &Value) -> Result<Value, Response>` — result `{"id","title","url","slides":["att id", ...]}`.
  - `pub async fn slides_read(sorarin: &Sorarin, google: &Google, sub: &str, id: &str) -> Result<Value, Response>` — `{"id","title","slides":["text", ...]}`.
- Tool ids `"slides"`, `"slides_create"`, `"slides_read"`; `TOOLS` gains `("slides", DRIVE_FILE)`; `ALL` becomes 7; `label("slides") == "Google Slides"`; `FILE_TOOLS` gains `SLIDES`; `is_google` and `activity` gain both names.
- Write-tool description in the plan card (inside `rencana`): title and one line per slide in `steps`, so the owner confirms an outline.

- [ ] **Step 1: Write the failing spec test** in `services/tools/google.rs`: with `["slides"]` installed, `names()` contains `slides_create` and `slides_read`, `rencana`'s `calls` enum contains `slides_create`, and `prompt_line(&["slides"])` says `Google Slides` (not Gmail).
- [ ] **Step 2: Run it — FAIL.**
- [ ] **Step 3: Implement `slides_create`**: token for `slides` → `deck::parse(slides arg)` → `create_presentation` → `record(..., "slides", "sora")` → `frames` → three `batch_slides` calls → `presentation_text` sanity (skip) → `page_thumbnails` → download each page → `attachments` put (source `presentasi`, name `{title} {n}.png`, mime `image/png`) → `records::deck_add` → `in_folder(add_parent)` → result. Any error after creation: `delete_file`, delete stored attachments (`attachments::remove`), return the mapped error. Images: for each `att:<id>`, read bytes through `records::attachment` + `Files` (as `drive_save` does), `upload_file` into the Sora folder, use `https://drive.google.com/uc?export=download&id={id}`, and `delete_file` after the last batch.
- [ ] **Step 4: Implement `slides_read`** through `sora_file(sub, id, "slides")` + `presentation_text`.
- [ ] **Step 5: Run the tests — PASS.** Then commit — `feat(presentations): create and read a deck`

---

### Task 5: `GET /library?kind=presentation`

**Files:** `server/src/http/handlers/library.rs`

**Interfaces:** `kind` query (`image` default, `presentation`); presentation items `{id, title, url, slides, created}`, `next_cursor` = last `created`.

- [ ] **Step 1: Add `kind` and the branch** (`records::decks` for presentation, existing SQL for image).
- [ ] **Step 2: Test** in `library_tests.rs`: a stored deck comes back on `?kind=presentation` and not on `?kind=image`; an unknown `kind` is `400`.
- [ ] **Step 3: Commit** — `feat(library): list decks by kind`

---

### Task 6: Server integration test of a whole deck

**Files:** `server/tests/common/mod.rs` (mock slides routes: `POST slides.googleapis.com/v1/presentations`, `…:batchUpdate`, `GET …/presentations/{id}`, `GET …/pages/{p}/thumbnail`, `GET` the fake thumbnail URL, `DELETE drive/v3/files/{id}`; `POST drive/v3/files` must answer a file id for a presentation mimeType, not a folder), `server/tests/integrations_tests.rs`.

- [ ] **Step 1: Test** `a_deck_is_created_laid_out_and_listed`: plan calls `slides_create` with two slides and one `att:` picture; assert the file id, the three batch calls, one attachment per page with `source = "presentasi"`, the deck row on `/library?kind=presentation`, and the temporary Drive upload deleted.
- [ ] **Step 2: Test** `a_failed_deck_leaves_nothing`: the third batch returns 500; assert the presentation was deleted, no attachment rows, no deck row.
- [ ] **Step 3: Run `cargo test --test integrations_tests --test library_tests` — PASS.** Commit — `test(presentations): a whole deck, and one that fails`

---

### Task 7: The app reads decks

**Files:** `app/lib/features/library/data/library_repository.dart`, `app/test/features/library/library_repository_test.dart`

**Interfaces:**
- `class LibraryDeck { final String id; final String title; final String url; final List<String> slides; final int created; String get cover => 'att:${slides.first}'; int get count => slides.length; }`
- `Future<CursorPage<LibraryDeck>?> decks({String? cursor, int limit = 30})` — `GET /library?kind=presentation&limit=…`, snapshot + prefetch like `page()`.

- [ ] **Step 1: Test** the URL asked and the parse (`slides` list, title, url), plus a 500 returning null.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: `flutter analyze` on the touched files; commit** — `feat(library): read decks`

---

### Task 8: The deck viewer and the Library tabs

**Files:** `app/lib/features/library/view/deck_viewer.dart` (new), `library_page.dart`, `app/test/features/library/library_page_test.dart` (new)

**Interfaces:**
- `class DeckViewer extends StatefulWidget { const DeckViewer({super.key, required this.title, required this.slides, this.url}); }` — `PageView` of `att:` pictures, counter `n / N`, Share (`sharePicture`) of the current page, and Open in Google Slides (`url`) when present.
- `LibraryPage` uses `DefaultTabController(length: 2)` with tabs `l.libraryTabPresentasi` and `l.libraryTabPictures`, index 0; each tab keeps its own `Paged` and scroll.

- [ ] **Step 1: Write the page test** — two tabs exist, Presentasi is selected, a deck's cover shows, tapping it opens `DeckViewer`, switching to Gambar shows the pictures grid.
- [ ] **Step 2: Implement, reuse `_Tile`/`Paged`, keep the picture page as it is.**
- [ ] **Step 3: `flutter analyze`; commit** — `feat(library): decks in their own tab`

---

### Task 9: The chat card

**Files:** `app/lib/features/chat/openui/openui_view.dart`, `app/test/features/chat/openui_view_test.dart`, `server/src/services/tools/rich_ui.rs`

**Interfaces:**
- `Deck(title, images[], url?)` — images are `att:` ids; the card is a cover with the title over it, "N slide" under it, tap opens `DeckViewer`, and a trailing button opens `url`.

- [ ] **Step 1: Write the failing app test** — `Deck("Rencana Q1", ["att:1","att:2"], "https://docs.google.com/presentation/d/abc/edit")` shows the title and "2 slide", tapping opens `DeckViewer`.
- [ ] **Step 2: Implement the case** using `_storedPhoto`/`_photo`.
- [ ] **Step 3: Server prompt** — add `Deck(title, images[], url?)` to `rich_ui::PROMPT` and the test's component list, plus one rule: after `slides_create`, draw exactly one `Deck` from the result's `slides` ids and `url`, with a 1-2 sentence reply.
- [ ] **Step 4: `flutter analyze`; run the two openui tests once at the gate; commit** — `feat(chat): a deck card`

---

### Task 10: Installing Slides

**Files:** `app/lib/features/integrations/data/integrations_repository.dart`, `view/widgets/tool_tile.dart`, `view/widgets/connector_tile.dart`, `view/widgets/tool_texts.dart`, `view/integration_detail_page.dart`, `app/lib/l10n/native_text.dart`, `app/lib/features/chat/view/widgets/plan_card.dart`, `app/lib/features/chat/view/chat_view.dart`, `app/assets/integrations/slides.png`, the four ARB files

**Interfaces:** tool id `"slides"`, scope `driveFileScope`; texts `integrationsToolSlides`, `integrationsSlidesDesc`, `integrationsSlidesCan`, `integrationsSlidesNever`, `pluginStorySlides`, `pluginAskSlides`; library texts `libraryTabPresentasi`, `libraryTabPictures`, `libraryDeckSlideCount`, `libraryDecksEmptyTitle`, `libraryDecksEmptyBody`, `libraryOpenInSlides`.

- [ ] **Step 1: Add the strings in the four ARB files** (en template + `@` metadata) and run `flutter gen-l10n`.
- [ ] **Step 2: Add `slides` to `integrationScopes`, `integrationLogo`, `_logos`, `integrationLabel`, `toolName/Description/Can/Never`, `pluginAbout`, `googleTools`, `_integrationOf`, and the Drive-picker set.**
- [ ] **Step 3: Add `app/assets/integrations/slides.png`** (Google's Slides product mark, 512 px) and check it loads in the tile.
- [ ] **Step 4: `flutter analyze`; commit** — `feat(integrations): Google Slides`

## Self-Review

- Spec FR-001..FR-011 map to Task 1 (001), Task 4 (002,003,004,008,009), Task 9 (005), Task 8 (006), Task 5 (007), Task 10 (010,011).
- Review Focus: text that overflows a box (Slides clips it — acceptable, documented), a page whose thumbnail downloads slowly (whole deck waits, capped at 30), an expired token mid-deck (Task 6 test), a deck at 51 (Task 3 prune), an `att:` picture deleted before use (Task 4 skips that image and says so).