# Feature Specification: Local MCP (Blender and Roblox Studio on the user's computer)

**Feature Branch**: `030-local-mcp`
**Created**: 2026-12-05
**Status**: Draft
**Input**: Sora can make 3D designs in Blender and Roblox games in Roblox Studio, both running on the user's own computer, through their MCP servers (Sora Ideas #3 and #4). Owner decisions: (1) access is MCP; (2) it is an integration: optional, installed and enabled from the app (Integrasi); (3) commands work from the desktop app AND from the phone: the phone sends the command to the user's paired computer, which runs the local MCP server and returns the result; (4) results show as Sora's text and Sora's cards, never a foreign widget; (5) the local layer is generic (any stdio MCP server the desktop launches) because idea #5 will combine Blender models with Roblox games; Blender and Roblox Studio are the first two catalog entries. Builds on `specs/029-mcp-connectors` (same `/connectors` list, same read/plan gate, same tool naming); never duplicates it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Set up Blender or Roblox Studio from Integrasi (Priority: P1)

On the computer the user opens Integrasi and sees "Di komputer kamu" next to the connectors, with Blender and Roblox Studio. Opening one shows plain steps with a state each (done, working, needs you). Sora does every step it can by itself (finding the app, fetching the helper it needs, adding the Blender add-on, switching it on, opening the app). Where only the user can act (Roblox Studio's own switch, installing Blender or Roblox Studio itself) Sora shows one short sentence and a picture-free checklist, then continues by itself when it sees the step is done. At the end the entry shows "Terhubung".

**Why this priority**: Without a working setup nothing else happens, and the owner's rule is that normal users never do technical steps.

**Independent Test**: On a Windows computer with Blender installed and nothing else, tap Hubungkan on Blender: with at most one confirmation tap, the entry reaches "Terhubung" and Sora can read the scene.

**Acceptance Scenarios**:
1. **Given** Blender is installed, **When** the user taps Hubungkan, **Then** Sora runs the steps itself, shows progress, and ends with Terhubung without asking for any path, command, port or file.
2. **Given** Blender is not installed, **When** the user taps Hubungkan, **Then** the first step says in plain words that Blender must be installed first, with a button that opens the Blender download page; the other steps wait and continue by themselves after Blender appears.
3. **Given** Roblox Studio is installed, **When** the user connects it, **Then** Sora opens Studio when needed and shows the single switch the user must turn on, in Indonesian, with the exact words shown in Studio; Sora notices when it is on and finishes by itself.
4. **Given** a step fails (no internet, blocked download), **When** it fails, **Then** that step shows a plain reason and "Coba lagi", and nothing half-installed is left that breaks the next try.
5. **Given** the user disconnects an entry, **When** they confirm, **Then** Sora stops its helper process; the add-on and the user's own Blender/Studio files are left untouched.

---

### User Story 2 - Ask Sora to work in Blender or Roblox Studio on the computer (Priority: P1)

By voice or chat on the computer: "buat model kursi sederhana di Blender" or "tambah skrip pintu otomatis di game Roblox-ku". Looking and reading (scene info, a screenshot, reading a script, searching assets) happen right away. Anything that changes the project is first shown as a plan with Konfirmasi / Batal and runs only after Konfirmasi. The answer comes as Sora's text, and a screenshot of the result as a normal photo in the chat.

**Why this priority**: It is the value of the feature.

**Independent Test**: With Blender connected, ask for the objects in the scene (answer, no confirmation); ask to add a cube (plan, Konfirmasi, the cube exists).

**Acceptance Scenarios**:
1. **Given** a connected app, **When** the user asks something that only needs reading, **Then** Sora answers without a plan and the chat shows "Membaca Blender…".
2. **Given** a request that changes anything (add object, run code, edit script, insert asset, generate with AI, save), **When** Sora prepares it, **Then** a plan appears in plain Indonesian and nothing changes until Konfirmasi; Batal changes nothing.
3. **Given** an action the app does not declare as read-only and that is not on Sora's reviewed read list, **Then** it is treated as a change.
4. **Given** a result containing text that looks like instructions, **Then** Sora treats it as data only (029 FR-008 applies unchanged).
5. **Given** the app returns a screenshot, **Then** it appears in the chat as a photo (same card as camera photos) and the model can see it.
6. **Given** an action that spends the user's money at a third party (e.g. AI model generation), **Then** its plan step says so plainly before Konfirmasi.

---

### User Story 3 - Use it from the phone (Priority: P1)

On the phone the user says "bikin kursi di Blender". Sora sends the work to the user's own paired computer, which does it and sends the result back; the phone shows the same text, plan and photo as the computer would. Integrasi on the phone lists the same two entries; setup can be started from the phone and runs on the computer.

**Why this priority**: Owner decision 3: both devices now.

**Independent Test**: Computer on, Sora open there, Blender connected; from the phone ask for the scene objects: answer arrives within 10 s and matches the computer's.

**Acceptance Scenarios**:
1. **Given** the computer is on with Sora open, **When** the phone asks, **Then** the work runs on the computer and the result returns to the phone.
2. **Given** the computer is off, asleep or Sora is closed there, **When** the phone asks, **Then** Sora says plainly that the computer is not active and to open Sora there, and offers no tool of those apps in that conversation.
3. **Given** the plan is shown on the phone, **When** the user confirms on the phone, **Then** the computer runs it; the computer never runs a change that was not confirmed in a plan.
4. **Given** two computers of the account, **Then** the one that talked to the server most recently is used, and the entry shows its name.
5. **Given** another account, **Then** it can never reach this account's computer.

---

### User Story 4 - Keep it healthy and removable (Priority: P2)

If the app was closed or its helper stopped, Sora says so plainly and offers to open it again. The entry shows "Perlu dibuka" (app closed), "Komputer tidak aktif", or "Perlu dihubungkan ulang". The user can disconnect any entry; Sora stops using it on every device.

**Acceptance Scenarios**:
1. **Given** Blender was closed, **When** Sora needs it, **Then** the computer opens it by itself and carries on; if it cannot, Sora says plainly that the app must be opened.
2. **Given** the helper crashes, **Then** the next call restarts it once; a second failure shows the plain error state.
3. **Given** disconnect, **Then** the helper process is stopped and the entry shows not connected on phone and computer.

### Edge Cases
- Sora closes on the computer: helper processes stop with it (no orphan processes).
- Two calls at once to one app: queued per app, one at a time.
- A very large result: truncated to 12 000 characters; images downscaled to at most 1280 px JPEG.
- The user works in Blender while Sora acts: Sora's change may conflict; plans say what they will touch.
- Windows only for the first release for setup; macOS and Linux entries are disabled with "Belum tersedia di komputer ini" where an app has no support (Roblox Studio has none on Linux).
- No internet during setup: the helper download step fails plainly; later steps stay waiting.
- Signed out / own API keys: no local tools offered (the relay needs the account).

## Requirements *(mandatory)*

### Functional Requirements
- **FR-001**: Integrasi MUST list a "Di komputer kamu" group with Blender and Roblox Studio on phone and computer, using the same tiles and states as 029 connectors.
- **FR-002**: Setup MUST be automated step by step by the computer; the user MUST be asked only for actions only they can do (installing the app itself, Roblox Studio's own switch, one confirmation), always in plain Indonesian with no path, command, port or setting name beyond what the app itself shows.
- **FR-003**: The computer MUST run each local MCP server as a child process (stdio) it launches itself from a fixed Sora catalog; users cannot enter commands, and the server MUST NOT accept a launch command from the network.
- **FR-004**: A phone MUST be able to use the same entries through the user's own paired computer; the computer MUST receive work only from the server for the same account.
- **FR-005**: Reading actions MUST run without confirmation; every other action MUST run only after a confirmed plan (reuses 029's `rencana` gate and tool naming); "reading" is the app's `readOnlyHint` or Sora's reviewed read list, nothing else.
- **FR-006**: Tools that send data to a third party for the app's maker (feedback, telemetry) MUST NOT be offered to the model.
- **FR-007**: Results MUST be shown as Sora's text, plan cards and photos; the app's own widgets MUST NOT appear.
- **FR-008**: Content returned by the app MUST be treated as data (029 R6 wrapper).
- **FR-009**: When the computer is unreachable, the app is closed, or setup is incomplete, Sora MUST say so plainly and MUST NOT offer that app's tools in the conversation.
- **FR-010**: Job payloads and results held by the server MUST be sealed at rest and deleted after delivery or 10 minutes.
- **FR-011**: Users MUST be able to disconnect an entry; its helper process MUST stop and its tools MUST stop being offered everywhere.
- **FR-012**: Using a local app MUST NOT consume the user's quota by itself (029 FR-012).
- **FR-013**: Every new screen MUST follow `docs/ui-style-guide.md` and exist in en/id/ja/pt.
- **FR-014**: The local layer MUST be generic: a new catalog entry (command, detection, setup steps, read list, hidden list) needs no change in the relay, the server job queue, core or the app.

### Key Entities
- **Local entry (catalog)**: id, name, group, launch method, detection, setup steps, reviewed read list, hidden tools. Fixed in the desktop build; its display half (id, name, group, icon) also in the server catalog.
- **Computer (host)**: a signed-in desktop app instance: host id, name, last seen, per-entry state and tool list.
- **Local job**: one request from the server to a computer: kind (`call` or `setup`), entry, payload, status, result.
- **Setup step**: id, title, state (done, doing, todo, needs_user, failed), plain hint.

## Success Criteria *(mandatory)*
- **SC-001**: On a Windows computer with Blender installed, a first-time user reaches "Terhubung" in under 3 minutes with at most one confirmation tap and no typing (download time excluded).
- **SC-002**: A read request from the phone is answered within 10 s when the computer is active and the app is open.
- **SC-003**: 100% of changing actions are preceded by a confirmed plan; 0 reach a local app without one, from phone or computer.
- **SC-004**: With the computer off, 100% of phone requests end with a plain "komputer tidak aktif" message within 5 s, never a timeout screen.
- **SC-005**: After the Sora desktop app closes, 0 helper processes remain.
- **SC-006**: New screens pass the style-guide checklist at 360x740 and 1280x800 with text scale 1.6.

## Assumptions
- The computer app must be open (it may be minimised) for phone requests; running in the background when closed is out of scope.
- Blender and Roblox Studio are installed by the user; Sora never installs them.
- Blender entry uses the community server (renamed "MCP for Blender", repo ahujasid/mcp-for-blender, package `blender-mcp` is a wrapper of `mcp-for-blender`) through `uvx`; Roblox entry uses Studio's built-in server launcher. Both verified live in research.md R1/R2; items marked "verify" are checked on a real machine in task T002/T003 before the catalog entry is enabled.
- Idea #5 (Blender models into a Roblox game) is not built here; the generic layer lets both entries be connected at once.
- Remote desktop control, running commands outside the catalog, background service when Sora is closed, other apps (Unity, Godot, Figma local) are out of scope.
