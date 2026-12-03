# Implementation Plan: Marketing Landing Page

**Spec**: `specs/026-marketing-page/spec.md`
**Branch**: `feat/marketing-page`
**Scope**: `web/` only (Cloudflare Worker). No app, core or server change.

## Technical Context

- **Runtime**: Cloudflare Worker (TypeScript ES modules); `web/src/index.ts` routes, `web/src/pages.ts` returns HTML strings, deployed with `cf deploy`.
- **Rendering**: one HTML string per language, inline CSS, zero JS. Fonts: Satoshi (Fontshare CDN) + Inter (Google Fonts), system fallbacks.
- **Tests**: `bun test web/src/home.test.ts`; no dependency added, Bun runs TS directly and is already on the dev machine.
- **Constraints**: privacy and 404 output unchanged; no new npm dependency; no paid API.

## Constitution Check

- **Smallest complete change**: copy and CSS live in one new file `web/src/home.ts`; `pages.ts` keeps privacy/404 and its `page()` helper; `index.ts` adds two routes.
- **Evidence**: layout measured in headless Chromium at 360 and 1440 (no horizontal overflow), screenshots reviewed; the root agent runs the final render check.
- **Privacy**: no analytics, no external images, no user data; the only external requests are the two font CDNs.
- **Languages**: Indonesian is the writing language; English is a full string table, not a partial overlay.

## Approach

1. **`web/src/home.ts`**: `Lang = "id" | "en"`, one `copy` object per language with every visible string, and `home(lang)` rendering the shell and sections from that table.
2. **Shell**: head (title, description, Open Graph, theme-color, inline SVG orb favicon, font links), skip link, sticky nav, footer; white paper, `#0a0a0a` text, muted `#666`, hairline `#e6e6e6`.
3. **Sections**: hero (grid backdrop, headline, subhead, two CTAs, three accent pills, CSS phone stage with chat and plan card plus two floating cards), four alternating feature rows with CSS vignettes, a four-card bento, works-on strip, four pricing cards, FAQ with `details`, dark CTA, footer.
4. **Accents**: orange `#ec8434`, teal `#86c1a1`, lilac `#c095e6`, plum `#aa65a0`, used only on small marks and vignette details.
5. **Routes**: `/` -> `home("id")`, `/en` and `/en/` -> `home("en")`; everything else unchanged.
6. **Test**: `web/src/home.test.ts` checks language attributes, one `h1`, landmarks, cross-language links, Play URL, privacy link, four tiers and prices, FAQ count, absence of `img`/`script` and of copy leaking between the tables.

## Files

| File | Change |
|------|--------|
| `web/src/home.ts` | new: string tables + page |
| `web/src/pages.ts` | old `home` removed; privacy, 404 and `page()` kept |
| `web/src/index.ts` | import `home` from `./home.ts`, add `/en` |
| `web/src/home.test.ts` | new: Bun assertions |
| `web/package.json` | `test` script (`bun test`) |

No data model, contracts or migrations: the page has no stored state.

## Verification (run by the root agent)

- `cd web && bun test src/home.test.ts`
- Render check: `/` and `/en` at 360 px and 1440 px, keyboard focus walk, reduced-motion emulation.
- Privacy and 404 unchanged: `git diff main -- web/src/pages.ts` shows only the `home` removal.