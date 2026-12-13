# Feature Specification: Medication Reminder

**Feature Branch**: `feat/045-medication-reminder`

**Created**: 2026-12-14

**Status**: Draft

**Input**: User description: "Pengingat minum obat. Halaman Obat yang tampilannya sama persis dengan Agenda, tapi daftar agenda diganti daftar obat. Strip tanggal: angka diganti centang hijau bila semua obat hari itu sudah diminum; tanda merah bila ada yang terlewat. Sora bisa menambah obat (menanyakan nama, dosis, waktu minum pagi/siang/sore/malam, jam pengingat yang ditentukan user, lama pengobatan langsung atau dihitung dari jumlah obat dibagi dosis harian) dan membuat jadwal pengingatnya lewat Agenda. Sora mencatat obat yang sudah diminum beserta jam dan tanggalnya, menjawab sudah/belum. Bila ada lebih dari satu obat hari itu Sora tanya yang mana; bila satu, langsung ditandai. Bila lewat jam dan belum diminum, Sora mengingatkan lagi, kecuali pengingat dimatikan atau di-snooze."

## Clarifications

### Session 2026-12-14

- Q: How often does Sora repeat a reminder for an untaken dose? → A: Every 15 minutes, for up to 2 hours.
- Q: Do dose reminders in the Agenda also go to Google Calendar? → A: The owner chooses; off by default.
- Q: Tablets only, or other forms too? → A: Also syrup and drops (ml, sendok, tetes).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add a medicine by talking to Sora (Priority: P1)

The owner tells Sora "tambahin obat amoxicillin dong". Sora asks only for what is missing: the medicine name (if not said), the dose (how many times a day and how much per dose: ¼, ½, 1 or more tablets/capsules, or an amount of syrup or drops in ml, sendok or tetes), when to take it (pagi, siang, sore, malam), the reminder time for each of those slots (the owner decides), and how long the treatment lasts — either asked directly ("7 hari") or worked out from how much medicine the owner has (tablets, or ml of syrup) divided by the daily dose. Sora then saves the medicine and puts its dose reminders into the Agenda.

**Why this priority**: Without medicines in the list nothing else in the feature works, and Sora is the main way the owner adds them.

**Independent Test**: Ask Sora to add a medicine with only its name; answer each follow-up; check the medicine appears on the Obat page and each dose time appears in the Agenda for every day of the treatment.

**Acceptance Scenarios**:

1. **Given** no medicines, **When** the owner says "tambahin obat" without a name, **Then** Sora asks the name first, then the dose, the times of day, the reminder time for each, and the duration, one missing item at a time.
2. **Given** the owner says "amoxicillin 3 kali sehari 1 tablet, pagi siang malam, jam 7, 13, 20, selama 5 hari", **When** Sora handles it, **Then** Sora asks nothing more, saves it, and confirms in one short sentence.
3. **Given** the owner says they have 10 tablets of a medicine taken ½ tablet twice a day, **When** Sora asks the duration and the owner gives the tablet count instead, **Then** Sora works out 10 days and says so in its confirmation.
4. **Given** a saved medicine, **When** the owner opens the Agenda, **Then** each dose shows at its reminder time on every day from the start date to the end date.

---

### User Story 2 - Tell Sora a medicine was taken (Priority: P1)

The owner says "ingetin dong, gue udah minum obat". If only one medicine dose is due today and not yet taken, Sora marks it taken right away with the current date and time. If more than one is due, Sora asks which one, then marks it.

**Why this priority**: Recording doses is what makes the reminder, the check marks and Sora's answers correct.

**Independent Test**: With one medicine scheduled today, say "udah minum obat" and check it is marked taken with the time; with two medicines, check Sora asks which one first.

**Acceptance Scenarios**:

1. **Given** exactly one untaken dose due today, **When** the owner says "udah minum obat", **Then** Sora marks it taken at the current time and confirms ("Oke, amoxicillin pagi udah dicatat jam 07.12").
2. **Given** two or more medicines with untaken doses today, **When** the owner says "udah minum obat", **Then** Sora asks which one, listing them by name, and marks only the one(s) the owner names.
3. **Given** the owner names the medicine ("udah minum paracetamol"), **When** only one paracetamol dose is untaken, **Then** Sora marks it without asking.
4. **Given** all of today's doses are already taken, **When** the owner says "udah minum obat", **Then** Sora says everything for today is already recorded and records nothing extra.

---

### User Story 3 - Ask Sora whether a medicine was taken (Priority: P1)

The owner asks "gue udah minum obat belum hari ini?". Sora answers from the record: "udah" with which medicine and at what time, or "belum" with which ones are still due.

**Why this priority**: The owner relies on Sora to remember for them.

**Independent Test**: Mark one of two doses taken, ask Sora, and check it names the taken one with its time and the remaining one as not yet taken.

**Acceptance Scenarios**:

1. **Given** nothing taken today, **When** the owner asks, **Then** Sora says "belum minum obat" and names what is due.
2. **Given** a dose taken at 07.12 today, **When** the owner asks, **Then** Sora says "sudah minum obat", naming the medicine and 07.12.
3. **Given** the owner asks about an earlier day ("kemarin udah minum obat?"), **Then** Sora answers the same way for that day, with dates and times.

---

### User Story 4 - The Obat page (Priority: P2)

The owner opens **Obat** from the app drawer. It looks and behaves exactly like the Agenda page (same grid, week/month toggle, date strip, list below), except the list shows the medicines due on the selected day, each dose with its time, dose amount and a check to mark it taken. In the date strip, a day whose doses are all taken shows a green check instead of its number; a past day with a missed dose shows a red mark; other days show the number as usual.

**Why this priority**: A glanceable view of adherence; Sora alone already covers the core flow.

**Independent Test**: With a medicine over 3 days, take every dose on day 1, skip one on day 2; open Obat on day 3 and check day 1 shows a green check, day 2 a red mark, and day 3 its number until all its doses are checked.

**Acceptance Scenarios**:

1. **Given** the Obat page, **When** a day is selected, **Then** the list shows each dose due that day with medicine name, amount and time, ordered by time.
2. **Given** an untaken dose, **When** the owner taps its check, **Then** it is recorded as taken at the current time; tapping again undoes it.
3. **Given** every dose of a day is taken, **When** the strip shows that day, **Then** the number is replaced by a green check (today included).
4. **Given** a past day with at least one untaken dose, **When** the strip shows it, **Then** the day shows a red mark.
5. **Given** a day with no medicine due, **Then** it shows its number as usual.
6. **Given** a medicine on the list, **When** the owner taps it, **Then** a read-only detail opens; editing and deleting are separate actions from there.

---

### User Story 5 - Repeat reminders until taken (Priority: P2)

At each dose's reminder time the owner gets a reminder. If the dose is still not marked taken after that, Sora reminds again, until it is taken, unless the owner has turned medication reminders off or snoozed that reminder.

**Why this priority**: Missed doses are the problem the feature exists to solve.

**Independent Test**: Let a reminder pass without marking the dose; check a repeat reminder comes; snooze it and check none comes until the snooze ends; turn reminders off and check none comes.

**Acceptance Scenarios**:

1. **Given** a dose due at 13.00 not taken, **When** 13.00 passes, **Then** the owner gets a reminder naming the medicine and amount.
2. **Given** that dose is still not taken, **When** the repeat interval passes, **Then** Sora reminds again.
3. **Given** the owner snoozes the reminder, **Then** no reminder for that dose comes until the snooze ends.
4. **Given** the owner marks the dose taken (by voice, chat, the Obat page or the reminder itself), **Then** no further reminder for that dose comes.
5. **Given** medication reminders are turned off, **Then** no reminder comes, and doses are still listed and can still be marked.

### Edge Cases

- The owner marks a dose taken late (e.g. the morning dose at 11.00): it records the actual time and the day counts as complete.
- The owner says "udah minum obat" before a dose's time (e.g. evening dose at 17.00): Sora marks the next untaken dose of that medicine due today.
- A medicine taken more than once a day with only one dose taken: the day is not complete.
- The treatment ends: no doses or reminders after the end date; the medicine stays in history for past days.
- The amount on hand does not divide evenly by the daily dose: the duration rounds down to whole days and Sora mentions the leftover.
- The owner deletes a medicine: its future doses and Agenda reminders are removed; past taken records stay.
- The owner changes a medicine's times or dose: future doses and their Agenda reminders follow the change; past records stay unchanged.
- Two medicines share a name: Sora tells them apart by time or amount when asking which one.
- The device is offline when a dose is marked: it is kept and saved once back online, without losing the taken time.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The owner MUST be able to add a medicine with: name, amount per dose with its unit (tablet or capsule in quarters: ¼, ½, 1 or more; syrup in ml or sendok; drops in tetes), one or more times of day (pagi, siang, sore, malam), a reminder time for each, a start date and an end date or duration.
- **FR-002**: Sora MUST collect missing medicine details by asking only for what the owner has not said, and save the medicine once all are known.
- **FR-003**: When the owner gives the amount of medicine they have instead of a duration, the system MUST work out the duration as total amount ÷ (amount per dose × doses per day), in the same unit, rounded down to whole days.
- **FR-004**: Every dose of every medicine MUST appear as a reminder in the Agenda at its reminder time for each day of the treatment, and MUST update or disappear when the medicine is changed or deleted.
- **FR-004a**: Dose reminders MUST NOT be sent to Google Calendar unless the owner turns that on in a setting (off by default); turning it off removes the dose events already sent.
- **FR-005**: The system MUST record each taken dose with its date and time, and keep these records for past days.
- **FR-006**: When the owner tells Sora they took medicine without naming it, Sora MUST mark it directly if only one dose is untaken today, and MUST ask which medicine when more than one is.
- **FR-007**: Sora MUST answer whether the owner took medicine on a given day: "sudah" with the medicine and time taken, or "belum" with the doses still due.
- **FR-008**: The app MUST have an Obat page reached from the app drawer, identical in layout and behaviour to the Agenda page except that the list shows the selected day's doses with a check to mark each taken or undo it.
- **FR-009**: In the Obat date strip, a day whose doses are all taken MUST show a green check instead of its number; a past day with any untaken dose MUST show a red mark; other days show the number.
- **FR-010**: At a dose's reminder time the owner MUST get a reminder; while the dose stays untaken, a repeat reminder MUST follow every 15 minutes, for up to 2 hours.
- **FR-011**: The owner MUST be able to snooze a dose reminder and to turn all medication reminders off and back on; while off or snoozed, no reminder for the affected doses is sent.
- **FR-012**: Marking a dose taken anywhere (Sora, the Obat page, the reminder) MUST show the same state everywhere and stop its reminders.
- **FR-013**: Tapping a medicine opens a read-only detail; editing and deleting are separate actions.
- **FR-014**: All text the owner reads or hears MUST be in the app or spoken language, in everyday words.
- **FR-015**: Medication data and taken records MUST be stored privately per account, like the owner's other personal data.

### Key Entities

- **Medicine**: name, amount per dose and unit (tablet, kapsul, ml, sendok, tetes), list of dose slots (time of day + reminder time), start date, end date, optional total amount it was worked out from.
- **Dose**: one scheduled intake of a medicine on a given date and slot; derived from the Medicine.
- **Intake record**: a dose marked taken, with the date and the actual time.
- **Reminder settings**: medication reminders on/off, send dose reminders to Google Calendar on/off (default off), and per-dose snooze until a time.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The owner can add a medicine by voice in a single conversation, with Sora asking at most one question per missing detail.
- **SC-002**: "Udah minum obat" with one due medicine is recorded in one turn with no follow-up question; with two or more, in exactly one follow-up.
- **SC-003**: Sora's answer to "udah minum obat belum?" matches the record (medicine and time) in 100% of checks.
- **SC-004**: The Obat date strip shows the correct green check, red mark or number for every day of a 7-day test schedule.
- **SC-005**: An untaken dose produces a first reminder at its time and repeats every 15 minutes for up to 2 hours or until taken; with reminders off or snoozed, zero reminders arrive.

## Assumptions

- A snooze lasts 15 minutes unless the owner names another length.
- Default reminder times are offered when the owner has none in mind (pagi 07.00, siang 12.00, sore 16.00, malam 20.00), but the owner's choice always wins.
- Today shows its number (not red) until all its doses are taken; red is only for past days.
- The start date defaults to today, or tomorrow if every slot's time has already passed today.
- The dose reminders are part of the owner's own Agenda; they reach Google Calendar only when the owner's setting allows it.
