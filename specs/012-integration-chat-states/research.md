# Research: Integration States, Plans and Results in Chat

## R1. Embedding the real Google Sheets editor

- **Decision**: Not embedded. The viewer panel draws the sheet itself from its data (owner's choice after the finding below).
- **Rationale**: Google blocks Google-account sign-in from all embedded browser frameworks since 4 January 2021 (Google developer guidance, August 2020) and OAuth in Android WebView / WKWebView since 30 September 2021. An embedded editor cannot be signed in. Not reproduced on the phone in this session.
- **Alternatives**: WebView editor (blocked by the policy above); Android Partial Custom Tab with the real editor (owner chose the in-app grid instead).

## R2. Access to the owner's existing spreadsheets

- **Decision**: Sheets asks for `https://www.googleapis.com/auth/spreadsheets` (Google: "Sensitive"). A file is first opened from its link; the server remembers it (name, link) in the account's grant, so later requests name it.
- **Rationale**: Searching Drive by name needs `drive.metadata.readonly` or `drive.readonly`, which Google classes as "Restricted" (yearly CASA security assessment for a public app). `spreadsheets` cannot list files, but opens any spreadsheet the account can reach by id.
- **Alternatives**: restricted Drive metadata scope (rejected by the owner: CASA); Google Picker with `drive.file` (rejected by the owner earlier).
- **Consequence**: Sheets moves off `drive.file`. Sheets files Sora created stay reachable (spreadsheets covers them). Accounts whose grant lacks the new scope report Sheets as `reconnect`.

## R3. Sheets API calls

- **Read a tab as a grid**: `GET /v4/spreadsheets/{id}?ranges=<tab>!A1:Z200&fields=properties.title,spreadsheetUrl,sheets(properties(sheetId,title,index,gridProperties(frozenRowCount,frozenColumnCount)),data(rowData(values(formattedValue,userEnteredValue.formulaValue,effectiveFormat(textFormat(bold),backgroundColorStyle)))))`. `backgroundColor` is deprecated; use `backgroundColorStyle`.
- **Tabs only**: same call with `fields=properties.title,spreadsheetUrl,sheets.properties(sheetId,title,index)`.
- **Duplicate / rename a tab**: `POST /v4/spreadsheets/{id}:batchUpdate` with `DuplicateSheetRequest` / `UpdateSheetPropertiesRequest` (request names confirmed; their field bodies `sourceSheetId`, `insertSheetIndex`, `newSheetName`, `properties`, `fields` to be confirmed against the reference while implementing).
- **Write / clear**: `values:batchUpdate` with `valueInputOption=USER_ENTERED` (so typed dates and formulas behave as in the editor) and `values:batchClear`.
- **One cell from the panel**: `PUT /values/{tab}!{cell}?valueInputOption=USER_ENTERED`, then re-read that cell's formatted value.

## R4. Where the plan gate lives

- **Decision**: In `core` (shared by phone and desktop). Write tools are no longer callable directly: the model calls one tool, `rencana`, with the steps and the exact tool calls; core shows the plan and runs those calls only on the owner's answer.
- **Rationale**: FR-003/FR-005 need "nothing changes before confirm" and "exactly the listed steps, once". A prompt-driven card (the desktop-only OpenUI `@ToAssistant` buttons) is not guaranteed and a tap is just text. Today's Gmail gate (`send_blocked`, `user_turns`) lets any later user message unlock a send; the plan id replaces it (FR-015).
- **Alternatives**: OpenUI buttons (prompt-dependent, desktop-only `rich_ui`); per-tool `confirmed` flags (the model sets them itself).

## R5. How phases reach the app

- **Decision**: Core emits `Event::Status` with codes `activity.integration.<tool>.<phase>` plus an optional `|<file name>`; both hubs forward every `activity.*` Status as the reply's activity. Phases: `connecting` (the installed-tools fetch, or a link being opened), `reading` (read tools), `working` (a confirmed plan's calls), `finishing` (integration results back, the model writing the answer).
- **Rationale**: Core already emits `Status(activity(name))` before each tool, but the phone hub only logs Status and derives activity from `Event::Tool`; the desktop hub keeps Status as `ai_status`. Routing Status everywhere is one rule on each side (constitution IV) and keeps phases honest (each is a real step, no timers).
- **Alternatives**: a new `Event::Step` variant (more wire change for the same data).

## R6. Persisting plan and file cards

- **Decision**: Core appends fenced blocks to the reply text it stores: ```` ```plan {json} ```` and ```` ```file {json} ````. The owner's answer is stored as a user turn `[[plan:<id>:ok]]` / `[[plan:<id>:no]]`, shown as a "Konfirmasi"/"Batal" bubble. A card's final state is derived on restore: answered ok / no, or expired when another user turn follows.
- **Rationale**: Conversations already persist as text turns; `reply_text.dart` already splits a fenced ```` ```openui ```` block from the text. No new storage.
- **Alternatives**: a separate plan table on the server (new storage and sync for a derived state).

## R7. Sheet grid widget

- **Decision**: `two_dimensional_scrollables` `TableView` (flutter.dev package) for the grid: lazy in both directions with pinned header row/column.
- **Rationale**: A tab can be 26 × 200+ cells; nested ListViews do not pin row numbers while scrolling sideways. It is the Flutter team's own package. Checked: not in `pubspec.yaml` today.
- **Alternatives**: `DataTable` (builds every cell, no pinning).

## R9. Live cross-file references

- **Decision**: Data from another spreadsheet is written as `=IMPORTRANGE("<url>", "<Tab>!<range>")` by default (rencana's tool description says so); values are copied only when the owner asks for a copy.
- **Rationale**: IMPORTRANGE keeps the reference live (Google help 3093340: receiving documents refresh on source updates, hourly while open, and on open). Limits there: 10 MB per request; no volatile functions inside.
- **Access**: "The first time the destination sheet pulls data from a new source sheet, the user will be prompted to grant permission" (#REF! "You need to connect these sheets. Allow access"). The help page documents no API for granting it: belum terbukti that it can be granted programmatically, so Sora does not try an undocumented route. An IMPORTRANGE cell showing #REF! after a change is reported as "needs access allowed once in Google Sheets", and the panel offers to open the file.

## R10. Checking what was written (no unverified claims)

- **Decision**: The server's batch `write` uses `values:batchUpdate` with `includeValuesInResponse=true`, `responseValueRenderOption=FORMULA`, `responseDateTimeRenderOption=FORMATTED_STRING`, then reads the same ranges with `values:batchGet` (`FORMATTED_VALUE`). Each op reports what Google stored and shows. Core compares stored content with the plan (formulas exactly, numbers numerically, text after trimming) and turns the result into the summary lines and the file card itself; the model gets that report and is told to state nothing else. `duplicate_tab`/`rename_tab` are checked against the tab list read after the batch; `clear` against an empty read.
- **Error cells**: shown values `#REF!`, `#VALUE!`, `#N/A`, `#DIV/0!`, `#NAME?`, `#NUM!`, `#NULL!`, `#ERROR!`, `#SPILL!`, `#CALC!` are named with their cell.
- **Numbers**: a core tool `hitung` evaluates arithmetic (+ − × ÷, parentheses, percent, sum/average/min/max of a list) exactly with decimals; the prompt forbids stating a computed number that did not come from a cell, a formula result or `hitung` (FR-019).

## R8. Viewer panel placement

- **Decision**: `WindowSize.expanded` (≥ 1024 dp): the chat page becomes chat + panel side by side (panel ~45%, expandable to the full width). Smaller: the panel is pushed as its own route.
- **Rationale**: Matches the owner's ask (right on desktop, new page on mobile) and the app's existing `WindowSize` breakpoints.
