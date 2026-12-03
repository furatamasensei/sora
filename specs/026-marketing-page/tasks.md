# Tasks: Marketing Landing Page

**Spec**: `specs/026-marketing-page/spec.md` · **Plan**: `specs/026-marketing-page/plan.md`

## Phase 1 - Page

- [x] T001 Write `web/src/home.ts`: `Lang`, Indonesian and English string tables covering nav, hero, four features, extras, works-on, pricing, FAQ, CTA and footer.
- [x] T002 Build the shell: head meta (title, description, Open Graph, theme-color, SVG favicon, fonts), skip link, sticky nav with links + sign-in + primary pill + language switch, footer with privacy, support and AGPL note.
- [x] T003 Hero: one-line headline, two-line subhead, Play + ghost web CTAs, three accent pills, CSS phone stage with chat and plan card plus floating cards.
- [x] T004 Four alternating feature rows with CSS vignettes (chat/waveform, agenda + tasks, notes + bar chart, Google plan card), each in its accent colour.
- [x] T005 Extras bento, works-on strip, four pricing cards (Free start, Pro popular, Max $100, Ultra $200), FAQ details, dark final CTA.
- [x] T006 Responsive pass: 360 px and 1440 px rules; reduced motion; focus-visible; AA contrast tokens.

## Phase 2 - Wiring and tests

- [x] T007 Move `home` out of `web/src/pages.ts` (privacy, 404 and `page()` kept); route `/` and `/en`/`/en/` in `web/src/index.ts`.
- [x] T008 Write `web/src/home.test.ts` (Bun): language attributes, one `h1`, nav/footer landmarks, cross-language switch, Play link, privacy link, four tiers and prices, FAQ `details`, no `img`/`script`, no copy leak between tables.
- [x] T009 Add `"test": "bun test"` to `web/package.json`.
- [x] T010 Read both languages end to end for stray copy; check 360 px and 1440 px in headless Chromium.

## Done when

- `cd web && bun test src/home.test.ts` passes (root agent).
- `/` and `/en` render at 360 px and 1440 px without overflow; privacy, 404, API proxy and `/_files` unchanged.