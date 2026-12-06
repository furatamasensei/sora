# Implementation Plan: Presentations

**Branch**: `feat/presentation` | **Date**: 2026-12-06 | **Spec**: [spec.md](spec.md)

**Input**: `specs/037-presentations/spec.md`; design `docs/superpowers/specs/2026-12-06-slides-design.md`;
task-by-task plan `docs/superpowers/plans/2026-12-06-presentations.md`.

## Summary

The model writes a deck as a title and freely placed elements in page fractions; the server turns it into Google
Slides `batchUpdate` bodies, creates the file in the Sora folder, then stores each page's PNG as an account
attachment and a row in a new sealed `presentations` index. The app shows those pictures: a `Deck` card in the
chat and a Presentasi tab in Library, beside the existing Gambar tab.

## Technical Context

**Language/Version**: Rust (server), Dart/Flutter (app).

**Primary Dependencies**: existing Google helpers in `services/google.rs`, `Paged`/`PagedListView`, the
attachment byte path (`NotesRepository.image('att:<id>')`), `share_plus`, `url_launcher`.

**Storage**: one new sealed table `presentations` (blob per account); page PNGs are attachments with
`source = 'presentasi'`. No migration touches existing tables.

**Testing**: `cargo test --lib services::deck`, `cargo test --test presentation_tests`,
`--test library_tests`, `--test integrations_tests`; `flutter test` on the library, openui and integration tests.

**Constraints**: 30 slides, 14 elements per slide, 1200 characters per text; 16:9 page only; thumbnails do not
count toward the image quota; a failed deck leaves nothing.

**Scale/Scope**: six server files touched, one new module, one new table; four app files touched plus the
integrations plumbing, the four ARB files and one asset.

## Constitution Check

- **I. Evidence Before Conclusions**: every helper name and line comes from the recon pass recorded in the plan.
- **IV. No duplicate logic**: the slide geometry lives once, in `deck.rs`; the app draws pictures only, so no
  second renderer exists. The viewer is one widget shared by chat and Library.
- **Security**: no attachment endpoint becomes public; temporary Drive pictures are deleted after the deck is laid
  out; reads stay account-only.
