# Feature Specification: Marketing Landing Page

**Feature Branch**: `feat/marketing-page` (spec `026-marketing-page`)
**Created**: 2026-12-03
**Status**: Implemented
**Input**: Replace the plain home page of sorarin.app with a real marketing page in the spirit of dub.co (Feature Stack: nav, centered hero over a product visual, three feature pills, alternating feature sections, works-on strip, four-tier pricing, FAQ, dark final CTA, footer), built as one inline-CSS HTML response from the existing Cloudflare Worker. Indonesian by default at `/`, English at `/en`. Privacy, 404 and every non-page route stay untouched.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Understand Sora in one screen (Priority: P1)

Someone who has never heard of Sora opens sorarin.app. Without scrolling they see what Sora is (a personal assistant you talk or type to), what it does (agenda, tasks, notes, finance, Google), and how to get it (Google Play, web app). Scrolling reveals each feature with a small picture of the app UI, the devices it runs on, the four tiers, and answers to common questions.

**Why this priority**: The page exists to turn a visitor into an install.

**Independent Test**: Open `/` at 360 px and 1440 px: hero, pills, product visual, four feature sections, works-on strip, pricing, FAQ, CTA and footer all render, no horizontal scroll.

**Acceptance Scenarios**:

1. **Given** a visitor on a phone, **When** the page loads, **Then** the headline, subhead and both CTAs are visible without horizontal scrolling.
2. **Given** a visitor on a desktop, **When** the page loads, **Then** the hero visual (a phone showing a chat with a plan card) sits below the CTAs inside a single stage.
3. **Given** any visitor, **When** they tap "Download di Google Play", **Then** they land on Sora's Play Store listing.

---

### User Story 2 - Read the page in English (Priority: P2)

A visitor who does not read Indonesian switches the page to English; the same page renders from an English string table at `/en`, and the switch goes back to `/`.

**Why this priority**: The app supports four languages; the page must at least be readable in English.

**Independent Test**: `/` is fully Indonesian with an `id` document language; `/en` is fully English with `en`; each links to the other; no string from the other table appears.

**Acceptance Scenarios**:

1. **Given** the Indonesian page, **When** the visitor picks "English", **Then** `/en` shows the same layout in English.
2. **Given** the English page, **When** the visitor picks "Indonesia", **Then** `/` shows Indonesian.

---

### User Story 3 - Decide on a tier (Priority: P2)

A visitor compares Free, Pro, Max and Ultra (monthly), sees which one to start with and which is most popular, and reaches the FAQ for the rest.

**Why this priority**: Pricing is the second question after "what is it".

**Independent Test**: Four tiers render with name, price, short feature list and CTA; Free is marked as the start, Pro as most popular; FAQ items open and close with keyboard and pointer.

**Acceptance Scenarios**:

1. **Given** the pricing section, **When** it renders, **Then** Max shows $100/mo and Ultra $200/mo; Free and Pro show rupiah pricing.
2. **Given** a FAQ item, **When** it is activated by keyboard, **Then** its answer expands.

---

### User Story 4 - Reach it on a slow phone, with a screen reader (Priority: P3)

The page is one HTML response with inline CSS: no JS framework, no external images, fonts with system fallbacks. Landmarks, heading order, focus rings, AA contrast and reduced-motion support hold.

**Independent Test**: HTML has one `h1`, nav/main/footer landmarks, a skip link, focus-visible styles; all text contrast at least 4.5:1; reduced-motion removes animation; no `<img>` and no framework script.

### Edge Cases

- Narrow phones (360 px): nav links wrap onto a second row; the hero visual scales down; no horizontal scrollbar.
- Font CDN blocked or offline: system font stack keeps the layout intact.
- `/en` with a trailing slash.
- The web app at `/app` may not exist yet: the link is just a link, the page never breaks.
- Very long feature text in one language does not overflow its column.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: `/` MUST serve the full marketing page in Indonesian; `/en` (and `/en/`) the same in English.
- **FR-002**: The home page MUST be one HTML response with inline CSS, no framework and no external images.
- **FR-003**: Navigation MUST offer Fitur, Harga, FAQ, a sign-in link and a primary "Coba gratis" button.
- **FR-004**: The hero MUST contain a one-line headline, a two-line subhead, "Download di Google Play" and a ghost "Buka di web" CTA, three feature pills and a CSS-built phone visual with a chat and a plan card.
- **FR-005**: Four alternating feature sections MUST describe voice/chat, agenda and tasks, notes and finance, Google Workspace with a plan card, each with a CSS-built vignette in its own accent colour.
- **FR-006**: A "works on" strip MUST list Android, Windows, macOS, Linux and Web (soon).
- **FR-007**: Pricing MUST show Free (start), Pro (most popular, price from Google Play), Max $100/mo and Ultra $200/mo, monthly.
- **FR-008**: FAQ MUST use details/summary and answer at least six common questions.
- **FR-009**: The page MUST end with a dark final CTA and a footer linking the privacy page, the language switch, support and the Atomik Labs copyright with an AGPL-3.0 note.
- **FR-010**: Meta tags MUST include title, description, Open Graph, theme-color and an inline SVG favicon.
- **FR-011**: `/privacy`, `/privasi`, the 404 page, the API proxy and `/_files` MUST behave exactly as before.
- **FR-012**: Every visible string comes from the page's own language table (no mixed-language labels).

### Key Entities

- **String table**: one object per language holding every visible string (nav, hero, features, pricing, FAQ, footer).
- **Page shell**: html document with its language, head meta, inline CSS, skip link and footer; shared by both languages.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Both pages render from a single response with no client data fetch and no layout shift after load.
- **SC-002**: 360 px and 1440 px show no horizontal overflow.
- **SC-003**: Page HTML stays around 40 KB (inline CSS included), with no JS.
- **SC-004**: Every interactive element is reachable and visible on focus by keyboard.

## Assumptions

- Pro's Play price is not in this repo, so the page shows "Rp —" with a note that the price follows Google Play, per the brief.
- No analytics, cookie banner or contact form is added; the support email stays the contact.
- The `/app` web app is not built yet; the ghost CTA links there anyway.
- English copy is written, not machine-translated.
- Verified while building: Play listing `org.atomiklabs.sora`; the page renders 40,034 chars (ID) and 39,775 (EN).