# Feature Specification: Sora Code

**Feature Branch**: `033-sora-code`
**Created**: 2026-12-05
**Status**: Draft (one external blocker open: see Assumptions and research.md R1)
**Input**: Idea #8 "Sora Code": a coding agent like Claude Code, for Sora. Sora's server holds the model access, each user has a usage quota (numbers are configuration, not code), the main model is DeepSeek V4.1 Flash, and users may pick other models at a marked-up price. Owner decisions: surfaces are a terminal CLI, a panel in the Sora desktop app, voice/text commands from the phone (the desktop executes), and IDE extensions (VS Code, JetBrains); delivery is phased with an MVP first. Screens follow `docs/ui-style-guide.md`.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Code with Sora in my terminal (Priority: P1) MVP

A signed-in user opens a terminal in a project folder and types `sora code`. The first time, the terminal shows a short code and a QR; the user approves it in the Sora phone app and the terminal continues signed in. Then a coding agent starts in that folder: it reads files, edits them, runs commands (asking before risky ones) and answers in the terminal. The user never creates, pastes or sees any provider account or key.

**Why this priority**: It is the whole product in its smallest surface; everything else is another way to reach the same agent.

**Independent Test**: On a clean computer with a paid Sora account, run `sora code` in an empty folder, approve on the phone, ask "make a hello world in Rust and run it": the file exists and ran, and the usage meter moved.

**Acceptance Scenarios**:

1. **Given** no saved sign-in, **When** the user runs `sora code`, **Then** a code and QR appear, and after approval on the phone the agent starts without any further step.
2. **Given** a saved sign-in, **When** the user runs `sora code` again, **Then** the agent starts at once.
3. **Given** the agent wants to run a command or edit outside the project folder, **When** it asks, **Then** the user must allow it; nothing risky runs unasked.
4. **Given** the user revokes the computer (`sora code logout` in the MVP; the phone's computer list in phase 2), **When** the agent next calls the model, **Then** it stops with a plain "sign in again" line.
5. **Given** the account has no plan that includes Sora Code, **When** the user runs `sora code`, **Then** it says so plainly and tells where to upgrade, without starting the agent.

---

### User Story 2 - A fair quota, the main model, and paid extras (Priority: P1) MVP

Every user has a monthly Sora Code allowance that depends on their plan. The main model (DeepSeek V4.1 Flash) draws from it at its normal rate. The user may pick another model from the offered list; those draw faster from the same allowance (a marked-up rate). `sora code usage` shows the percent used and the reset date. When the allowance is used up, the agent stops with a plain message and the reset date.

**Why this priority**: Without limits the owner pays for unbounded use; without extra models there is no profit lever.

**Independent Test**: With a tiny configured allowance, run the agent until it is refused: the refusal names the reset date, `sora code usage` shows 100 percent, and a marked-up model drained it faster than the main model for the same work.

**Acceptance Scenarios**:

1. **Given** allowance left, **When** the agent calls the main model, **Then** the call succeeds and usage rises by the model's real cost at the configured rate.
2. **Given** the user picks a marked-up model, **When** the same work runs, **Then** usage rises by cost times that model's markup.
3. **Given** the allowance is used up, **When** the agent calls any model, **Then** the call is refused with the reset date and the agent says it in plain words.
4. **Given** the user asks for a model not in the offered list or not allowed for their plan, **When** the call is made, **Then** it runs on the main model or is refused with a plain reason; never on a model the plan may not pay for.
5. **Given** the operator changes quotas, markups or prices in configuration, **When** the server restarts (or reloads its overrides), **Then** the new numbers apply with no app or CLI release.

---

### User Story 3 - Operator can switch the model supplier (Priority: P1) MVP

The owner can change where the model calls go, by configuration only: pooled OpenCode Go subscriptions (one per user slot, held by the server) or direct per-token access (OpenRouter today). Users and the CLI notice nothing.

**Why this priority**: Whether OpenCode's terms allow holding subscriptions for users is unresolved (research.md R1). If they forbid it, the product must keep working on direct per-token access.

**Independent Test**: Run the same prompt with the backend set to each supplier: both answer, both are metered into the same quota.

**Acceptance Scenarios**:

1. **Given** the backend is the direct supplier, **When** the agent calls the model, **Then** the supplier's reported cost is what is charged.
2. **Given** the backend is the pooled subscriptions, **When** the agent calls the model, **Then** the cost is computed from token counts and the configured price list, and each user is served from their own assigned subscription key.
3. **Given** a subscription key is out of allowance or rate limited upstream, **When** its user calls, **Then** the server tells the user "Sora Code lagi penuh, coba lagi sebentar" and never leaks the provider's message or key.
4. **Given** the backend is not configured, **When** anyone calls, **Then** the feature is closed (plain "belum tersedia"), never open for free.

---

### User Story 4 - Sora Code panel in the desktop app (Priority: P2, phase 2)

In the Sora desktop app the user opens "Sora Code", picks a project folder, and chats with the coding agent in a panel: messages, files changed, commands run, permission questions as Konfirmasi / Batal. The quota bar and model picker are in the panel.

**Why this priority**: The same agent for people who live in the app, not the terminal.

**Independent Test**: Open the panel, pick a folder, ask for a small change: the answer streams, a permission question appears, the diff shows, usage moves.

**Acceptance Scenarios**:

1. **Given** the desktop app is signed in, **When** the user opens the panel and picks a folder, **Then** a session starts with no further sign-in.
2. **Given** the agent asks permission, **When** the user taps Konfirmasi or Batal, **Then** it proceeds or stops accordingly.
3. **Given** the allowance is used up, **When** the user sends a message, **Then** the panel shows the plain quota message and the reset date.
4. **Given** the panel is open at phone size or desktop size with large text, **When** it is shown, **Then** nothing overflows.

---

### User Story 5 - Tell Sora from my phone to code on my computer (Priority: P3, phase 3)

By voice or chat on the phone: "Sora, in the sora-app project, fix the login bug". Sora shows a plan ("Kerjakan di laptop: ...") with Konfirmasi / Batal; after Konfirmasi the user's desktop (if on and opted in) runs the agent in that project and the phone shows progress and the result. Permission questions from the agent come to the phone as plans.

**Why this priority**: The owner's mobile-first workflow; depends on the desktop agent existing.

**Independent Test**: With the desktop app open and "terima tugas dari HP" on, send a coding task from the phone: it runs on the desktop and the phone shows the summary.

**Acceptance Scenarios**:

1. **Given** no desktop is online and opted in, **When** the user asks, **Then** Sora says the laptop is not available and nothing is queued beyond 10 minutes.
2. **Given** a task, **When** Sora prepares it, **Then** it appears as a plan first; nothing starts before Konfirmasi.
3. **Given** a running task asks permission, **When** it reaches the phone, **Then** the user can allow or deny there; no answer in 5 minutes means deny.
4. **Given** a project folder not registered on the desktop, **When** a task names it, **Then** it is refused; the phone can never choose arbitrary paths.

---

### User Story 6 - IDE extensions (Priority: P3, phase 4)

VS Code and JetBrains users start Sora Code from a command or button inside the IDE; it runs the same agent in the IDE's terminal for the open project, sharing the same sign-in and quota.

**Independent Test**: Install the extension, run "Sora Code: Start" in a project: the terminal opens with the agent signed in.

**Acceptance Scenarios**:

1. **Given** a signed-in computer, **When** the user runs the IDE command, **Then** the agent starts in the project folder.
2. **Given** no sign-in, **When** the command runs, **Then** the sign-in code and QR flow of User Story 1 is shown.

### Edge Cases

- The model supplier is down or slow: the agent says Sora Code is not answering; the user's quota is not charged for a failed call.
- A streamed reply is cut off mid-way: only tokens actually reported are charged; no double charge on retry.
- A call is made at the exact moment the allowance ends: the call that crossed the line finishes; the next is refused (same rule as the assistant's meter).
- Two terminals of one user run at once: both draw from the same allowance and the same assigned key.
- The user's plan is cancelled mid-month: the next call is refused with the plain "belum aktif" line.
- Prompts or code the model sees are the user's: logs on the server never store prompt or reply text, only token counts, model, cost and time.
- Provider data policy differs per model (OpenCode's docs list zero-retention exceptions): the model list the user picks from shows no promise beyond what the supplier states (research.md R6).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST provide a coding agent that works on the user's own computer, in a chosen project folder, reading and editing files and running commands, started from a terminal command `sora code`.
- **FR-002**: The system MUST sign the terminal in through the existing phone approval of a one-time code (no passwords, no provider keys typed by the user) and keep the sign-in until the user signs out or revokes it.
- **FR-003**: The user's computer MUST NOT hold any model provider key or subscription credential; model calls MUST go through the Sorarin server with the user's Sora sign-in only.
- **FR-004**: The server MUST meter every model call to the calling user against a per-user, per-period Sora Code allowance separate from the assistant's allowance, and refuse calls past it with the reset date.
- **FR-005**: The allowance for each plan MUST be configuration; with no allowance configured for a plan, Sora Code MUST be closed for that plan.
- **FR-006**: The system MUST offer a configured list of models; the main model (DeepSeek V4.1 Flash) MUST be charged at its cost rate and every other model at cost times its configured markup; a call MUST never run on a model outside the list or not allowed for the user's plan.
- **FR-007**: Prices (per million input and output tokens) and markups MUST be configuration; no price is a code constant, and the product MUST take the supplier's live price as the reference to set them.
- **FR-008**: The model supplier MUST be switchable by configuration between pooled OpenCode Go subscriptions and direct per-token access, with identical behaviour for users and the same metering.
- **FR-009**: With the pooled-subscription supplier, each user MUST be served from one assigned subscription key (sticky), keys MUST be shared by no more users than configured, and a key's upstream limit MUST not surface the provider's text or key to the user.
- **FR-010**: The server MUST NOT store prompt or reply text; it MUST record only token counts, model, cost charged and time.
- **FR-011**: The user MUST be able to see their percent used and reset date (`sora code usage`; later in the panel and the phone app).
- **FR-012**: The agent MUST ask the user before running commands or editing outside the project, by default; auto-approval MUST NOT be enabled by Sora Code defaults.
- **FR-013**: The user MUST be able to revoke a computer from the phone, after which its calls are refused.
- **FR-014** (phase 2): The desktop app MUST offer a Sora Code panel with folder choice, conversation, permission prompts, quota bar and model picker, built from shared looks and available in all app languages.
- **FR-015** (phase 3): The phone MUST be able to send a coding task to the user's own opted-in desktop only through a confirmed plan; the desktop MUST run only in project folders the user registered on that desktop; permission questions MUST be answerable from the phone and default to deny after 5 minutes.
- **FR-016** (phase 4): IDE extensions MUST start the same agent in the IDE terminal for the open project, with the same sign-in and quota.
- **FR-017**: Every message the user reads is plain Indonesian (and the four app languages in the app); errors never show codes, statuses, URLs or provider names.
- **FR-018**: The design MUST NOT depend on shipping a provider key or OpenCode account to users; if the supplier's terms forbid holding subscriptions for users, switching the supplier (FR-008) MUST be the only change needed.

### Key Entities

- **Code model**: id shown to the agent, upstream model name, markup, input/output price per million tokens, allowed plans.
- **Code allowance**: per user, per period, the amount used and the budget for the plan.
- **Supplier key slot**: one pooled subscription key and the users assigned to it.
- **Computer sign-in**: the session issued to a terminal or desktop through the phone approval.
- **Coding task** (phase 3): project name, prompt, state, summary, owner.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: From a clean computer to the agent answering its first prompt takes under 3 minutes including the phone approval.
- **SC-002**: 100% of model calls in testing are charged to the right user; 0 calls succeed past the allowance by more than the call that crossed it.
- **SC-003**: A change of quota, markup or price in configuration takes effect with 0 client releases.
- **SC-004**: Switching the supplier changes no client behaviour: the same scripted session passes on both.
- **SC-005**: 0 provider keys or subscription credentials appear in the CLI package, the app, logs, or any device (checked by search over build output and logs).
- **SC-006** (phase 2): The panel passes the style checklist and shows no layout errors on a phone and a desktop window at the largest text size.
- **SC-007** (phase 3): A phone task starts on the desktop within 5 seconds of Konfirmasi when the desktop is online.

## Assumptions

- **Blocker (not resolved here)**: OpenCode's Terms of Use (effective Nov 25, 2026) appear to forbid reselling or making an account, API key, credentials or Credits available to others and limit use to "your own internal use". Until the owner has OpenCode's written approval or a different supplier, the production supplier is direct per-token access; the pooled-subscription supplier is built and tested but not enabled for real users. See research.md R1.
- The coding agent engine is the OpenCode CLI run as a sidecar on the user's computer, pointed at Sorarin's server as its model provider (research.md R2, R3); whether Sora may redistribute or require it is a licence check (task T002).
- Plans that include Sora Code, their allowances and markups are the owner's to set later; defaults leave Sora Code closed.
- Signed-in users on Windows, macOS and Linux desktops; phone and web are not hosts for the agent.
- The agent works on local files only; Sora's own connectors (feature 029) and tools are not part of the coding agent in this feature.
- Out of scope: running the agent on Sora's servers (cloud sandboxes), team/shared quotas, billing a separate Sora Code plan (uses the existing plans), IDE-native chat UIs.
