# Feature Specification: Integrations Marketplace

**Feature Branch**: `010-integrations-marketplace`
**Created**: 2026-12-02
**Status**: Draft
**Input**: An "Integrasi" page, like the extension marketplaces of other assistants, where the user installs only the Google tools they want (Calendar, Sheets, Docs, Drive, Gmail). Nothing pushes the user to connect anything. Data a tool could hold goes to the tool when it is installed and to Sorarin's own storage when it is not; installing Calendar offers a two-way sync of what Sorarin already holds. Owner decisions: Gmail can only send (no reading mail), Drive only touches files Sora made (no full Drive), Gmail only (no other mail providers).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Browse and install a tool (Priority: P1)

The owner opens "Integrasi" from the drawer and sees a list of tools: Google Calendar, Google Sheets, Google Docs, Google Drive and Gmail. Each has an icon, a one-line description of what Sora can do with it, and a state: not installed, installed, or needs reconnecting. Opening a tool shows what Sora will be able to do and what it will never do (e.g. Gmail: "Sora bisa mengirim email atas namamu. Sora tidak bisa membaca emailmu."). Tapping "Pasang" asks Google for that tool's permission only. Once granted, the tool shows as installed and Sora can use it immediately, on every device of the account.

**Why this priority**: It is the marketplace itself: without it no tool can be chosen, and Calendar stops being something the user is nudged into.

**Independent Test**: With a fresh account, open Integrasi, install Google Calendar, then ask Sora "tambah meeting besok jam 9": the event appears in Google Calendar. Nothing else was installed and no other Google permission was asked for.

**Acceptance Scenarios**:

1. **Given** no tool is installed, **When** the owner opens Integrasi, **Then** all five tools are listed as not installed with their descriptions, and no screen elsewhere in the app asks them to connect Google Calendar.
2. **Given** the owner taps "Pasang" on a tool and grants Google's permission, **When** the grant succeeds, **Then** the tool shows "Terpasang" within a few seconds, and Sora's answers can now use it.
3. **Given** the owner cancels Google's permission screen, **When** they return to the app, **Then** the tool stays not installed with no error, and the owner can try again.
4. **Given** the owner is on a computer, **When** they open Integrasi, **Then** they see the same states, and installing explains plainly that it is done from the phone app.

---

### User Story 2 - Calendar data follows what is installed (Priority: P1)

Whether the owner or Sora adds, moves or deletes an event, the app first checks whether Google Calendar is installed. Installed: the event is written to Google Calendar and kept mirrored in Sorarin's Agenda. Not installed: the event lives in Sorarin's Agenda only, and nothing about Google is mentioned. Reading the schedule works the same in both cases.

**Why this priority**: The owner's main rule: nobody is forced to use a specific tool, and nothing is lost either way.

**Independent Test**: Without Calendar installed, ask Sora to add three events and read today's schedule: all show, no Google prompts. Install Calendar and add a fourth: it shows in both Google Calendar and the app.

**Acceptance Scenarios**:

1. **Given** Calendar is not installed, **When** the owner or Sora creates, edits or deletes an event, **Then** it is saved in Sorarin's Agenda, and no message mentions Google.
2. **Given** Calendar is installed, **When** an event is created, edited or deleted from the app or by Sora, **Then** the same change appears in Google Calendar and in Sorarin's Agenda.
3. **Given** Calendar is installed and Google is unreachable at that moment, **When** an event is saved, **Then** it is kept in Sorarin's Agenda and sent to Google later, and the owner is not shown an error.

---

### User Story 3 - Offer to sync what Sorarin already holds (Priority: P1)

When the owner installs Google Calendar and Sorarin's Agenda already holds events, a bottom sheet asks "Samakan agendamu dengan Google Calendar?" and says how many events Sorarin holds. "Samakan" sends Sorarin's events to Google and brings Google's events into the app, so both hold the same schedule. "Nanti saja" keeps them separate. Only changes made from then on are mirrored, and the offer can be found again on the Calendar tool's page.

**Why this priority**: Without it, events saved before installing would be stranded on one side, and the owner explicitly asked for the choice.

**Independent Test**: With 5 events in Sorarin and 3 different ones in Google, install Calendar and choose "Samakan": both sides end with the same 8 events and no duplicates.

**Acceptance Scenarios**:

1. **Given** Sorarin holds events and Calendar was just installed, **When** the grant succeeds, **Then** the bottom sheet appears once, showing the number of events Sorarin holds.
2. **Given** the owner chooses "Samakan", **When** syncing finishes, **Then** both sides hold the union of events, with no duplicates of events that were already mirrored, and the sheet reports how many events were matched.
3. **Given** the owner chooses "Nanti saja", **When** they later open the Calendar tool, **Then** a "Samakan sekarang" action is offered there.
4. **Given** Sorarin's Agenda is empty, **When** Calendar is installed, **Then** no bottom sheet is shown, and Google's events simply appear in the app.

---

### User Story 4 - Sora works with Sheets, Docs, Drive and Gmail (Priority: P2)

With a tool installed, the owner can ask Sora to work with it by voice or chat:

- **Sheets**: "bikin spreadsheet pengeluaran bulan ini" creates a sheet Sora fills in; Sora can add rows to and read the sheets it created.
- **Docs**: "tulis notulen rapat tadi ke Google Docs" creates a document; Sora can append to and read the documents it created.
- **Drive**: "simpan foto ini ke Drive" saves a file; Sora can list, open and share links to the files it put there.
- **Gmail**: "kirim email ke Andi, bilang aku telat 10 menit" drafts the email, reads the recipient, subject and body back, and sends it only after the owner confirms.

Every created file is put in a "Sora" folder in the owner's Drive, and Sora gives its link in the reply.

**Why this priority**: It is the value of the new tools, but each tool works on its own once the marketplace (P1) exists.

**Independent Test**: Install Gmail only; ask Sora to email yourself; confirm; the email arrives from your address. Ask Sora to read your inbox: it answers plainly that it can only send email.

**Acceptance Scenarios**:

1. **Given** a tool is not installed, **When** the owner asks Sora for something only that tool can do, **Then** Sora says plainly that the tool is not installed and how to install it from Integrasi, without trying to use it.
2. **Given** Gmail is installed, **When** Sora prepares an email, **Then** nothing is sent until the owner explicitly confirms the recipient and content in that conversation.
3. **Given** Gmail is installed, **When** the owner asks Sora to read, search or summarise their email, **Then** Sora says it can only send email.
4. **Given** Sheets, Docs or Drive is installed, **When** the owner asks Sora about a file Sora did not create, **Then** Sora says it can only work with files it created.
5. **Given** Sora created a file, **When** it replies, **Then** the reply includes the file's name and a link that opens it.

---

### User Story 5 - Uninstall and connection health (Priority: P2)

Each installed tool can be uninstalled from its page ("Copot"), after a confirmation that says what stops working. Uninstalling withdraws Sorarin's access at Google too. Sorarin's own data (e.g. the Agenda) stays. If the owner withdraws access from their Google account settings instead, or the grant stops working, the tool shows "Perlu disambungkan ulang". Sora says so plainly the next time it needs the tool, rather than failing silently.

**Why this priority**: Trust: the owner must be able to take access back as easily as giving it, and see when something stopped working.

**Independent Test**: Install Calendar, then remove Sorarin's access in the Google account's security settings. The Calendar tool shows "Perlu disambungkan ulang", and new events keep saving in the app. Reconnect, and pending events reach Google.

**Acceptance Scenarios**:

1. **Given** a tool is installed, **When** the owner confirms "Copot", **Then** the tool shows not installed on every device, Sorarin's access at Google is withdrawn, and Sorarin's own data is kept.
2. **Given** the grant was withdrawn outside the app, **When** the app or Sora next uses the tool, **Then** the tool shows "Perlu disambungkan ulang", and Calendar changes keep saving in Sorarin's Agenda.
3. **Given** a tool needs reconnecting, **When** the owner taps "Sambungkan ulang" and grants permission, **Then** the tool works again, and Calendar changes made meanwhile reach Google.

---

### Edge Cases

- The owner installs a tool with a different Google account than the one they signed in with: the tool shows which Google account it is connected to.
- Installing a second tool must not drop the permissions of tools already installed, and uninstalling one must not affect the others.
- Accounts that connected Google Calendar before this feature appear with Calendar already installed; their events keep syncing, and no sync offer is shown again.
- An event is edited in the app and in Google Calendar between two syncs: the newest change wins, and no edit made in the app is silently lost by a pull from Google.
- An event deleted on one side while the owner chose "Nanti saja": it is not brought back by a later sync.
- Very large calendars (thousands of events): the sync offer and the first sync still finish, without blocking the app.
- Sora is asked to send an email with an unclear recipient (a name matching several contacts, or no address): it asks which one before drafting.
- The owner's subscription has ended: tools stay installed, but Sora cannot use them while the account is closed, as for every other Sora feature.
- Google has not yet verified Sorarin for a tool's permission (see Assumptions): the install screen still works for the owner and testers.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The app MUST provide an "Integrasi" page reachable from the drawer, listing Google Calendar, Google Sheets, Google Docs, Google Drive and Gmail, each with its icon, a one-line description and its state (not installed / installed / needs reconnecting).
- **FR-002**: Each tool MUST have a detail view saying, in plain Indonesian, what Sora can and cannot do with it, which Google account it is connected to (when installed), and its actions (Pasang / Copot / Sambungkan ulang; Calendar also Samakan sekarang).
- **FR-003**: Installing a tool MUST ask Google only for that tool's permission. Gmail: send only. Drive, Sheets and Docs: only files Sora creates. Calendar: events.
- **FR-004**: Installation MUST be possible from the Android app. Computers MUST show the same states and explain that installing is done from the phone.
- **FR-005**: The installed state MUST be stored per account, so every device of the account and Sora see the same tools.
- **FR-006**: Nothing outside Integrasi may ask or nudge the owner to connect Google Calendar. The Agenda page's connect banner and button are replaced by a quiet link to the Calendar tool.
- **FR-007**: Event writes (from the app or Sora) MUST go to Sorarin's Agenda, and also to Google Calendar if and only if Calendar is installed and working. A failed Google write MUST be retried later without losing the event.
- **FR-008**: When Calendar becomes installed and Sorarin's Agenda holds at least one event not yet in Google, the app MUST show a bottom sheet offering to sync both ways, with "Samakan" and "Nanti saja". The same action MUST stay available on the Calendar tool's page.
- **FR-009**: A two-way sync MUST end with both sides holding the same events, without duplicating events already mirrored, and MUST report how many events were sent and received.
- **FR-010**: Edits made in the app MUST NOT be silently overwritten by an older or concurrent version pulled from Google. The newest change wins.
- **FR-011**: Sora MUST be offered only the abilities of installed tools. Asked for an uninstalled tool's ability, it MUST say plainly that the tool is not installed and point to Integrasi.
- **FR-012**: Sheets: Sora MUST be able to create a spreadsheet with a title and rows, add rows to it, and read the spreadsheets it created.
- **FR-013**: Docs: Sora MUST be able to create a document with a title and text, append text to it, and read the documents it created.
- **FR-014**: Drive: Sora MUST be able to save a file from the conversation (e.g. a photo or an attachment), list the files it saved, and give a link to any of them.
- **FR-015**: Files Sora creates MUST be placed in a "Sora" folder in the owner's Drive, and Sora's reply MUST include each created file's name and link.
- **FR-016**: Gmail: Sora MUST be able to compose and send an email from the owner's address. It MUST read back the recipient, subject and body, and send only after the owner's explicit confirmation in the same conversation. It MUST NOT offer to read, search or summarise email.
- **FR-017**: Uninstalling MUST require a confirmation, stop Sora from using that tool at once, and keep Sorarin's own data. It MUST withdraw Sorarin's access at Google and delete the stored grant when no installed tool still needs it.
- **FR-018**: When a tool's grant stops working (withdrawn or expired), the tool MUST show "Perlu disambungkan ulang" on every device, and Sora MUST say so the next time it needs the tool. Calendar writes made meanwhile MUST be kept and sent after reconnecting.
- **FR-019**: Accounts that connected Google Calendar before this feature MUST show Calendar as installed, with their sync continuing unchanged.
- **FR-020**: Tool grants MUST be stored sealed on the server, like the existing Calendar grant, and never sent to devices.
- **FR-021**: All texts on these screens and in Sora's replies about tools MUST be plain everyday Indonesian, with no codes or technical terms beyond the products' names.

### Key Entities

- **Tool**: one of Google Calendar, Sheets, Docs, Drive, Gmail. Has a name, an icon, a description, what it can and cannot do, and the Google permission it needs.
- **Installation**: an account's grant for one tool. Has the tool, the Google account it is connected to, the time it was installed, and its health (working / needs reconnecting). It is sealed, and lives on the server only.
- **Agenda event**: unchanged from 007-agenda, plus enough information to know whether and when it was mirrored to Google, so a two-way sync neither duplicates nor drops it.
- **Sora file**: a spreadsheet, document or Drive file Sora created for the account. Has the tool, the file's id, its name, its link and when it was created, so Sora can find "the spreadsheet I made yesterday".

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new user can install any one tool in under 30 seconds from opening Integrasi, and in at most 3 taps plus Google's own permission screen.
- **SC-002**: Users who install nothing never see a request to connect Google, and 100% of their agenda actions succeed.
- **SC-003**: After "Samakan", 100% of events are present on both sides with zero duplicates, for calendars of up to 2,000 events, finishing in under 1 minute.
- **SC-004**: No email is ever sent without the owner's confirmation in the conversation (0 unconfirmed sends in testing).
- **SC-005**: After access is withdrawn at Google, the tool shows it needs reconnecting the next time it is used, on 100% of attempts, and no agenda change made meanwhile is lost.
- **SC-006**: A change made in the app reaches Google Calendar within 1 minute when online, and within 1 minute of coming back online otherwise.

## Assumptions

- Google requires verifying Sorarin's use of sensitive permissions (Gmail send, Sheets, Docs) before more than 100 outside users can install those tools. Until verification passes, those tools work for the owner and test users, and verification is a release task outside this feature. Drive limited to Sora's own files and Calendar events do not need the yearly security audit.
- "Files the user picks" (opening an existing Drive file in Sora) is out of scope for this version: on Android it needs Google's web file picker. Sora works with the files it created.
- Installing uses the same Google account picker as signing in. The tool may be connected to a different Google account than the one used to sign in to Sora.
- The existing per-account sealed storage, the subscription gate and the server-side Calendar proxy remain. Sora reaches every tool through the Sorarin server; devices never hold Google grants.
- Glasses are hidden for now (owner decision); the glasses keep using tools through the same server once they return.
- Microsoft, Notion, Slack and other non-Google tools are not part of this version, but the Integrasi page lists tools in a way that more can join later.
