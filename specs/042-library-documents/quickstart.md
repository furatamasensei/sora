# Quickstart: Library Documents

1. Server unit test: `cargo test -p sorarin-server --lib library` — the page function keeps only Sora-made
   sheets/docs/slides/forms, newest first, and pages without repeats.
2. App tests: `flutter test test/features/library/` — documents parse from the contract; the Dokumen tab lists them
   and shows the empty state.
3. On the phone (debug run): ask Sora "buatkan spreadsheet anggaran", confirm the plan, open Library → Dokumen: the
   sheet is at the top; tap it: the sheet viewer shows its cells.
4. `curl -H "Authorization: Bearer <session>" "$API/library?kind=document&limit=2"` — matches
   [contracts/library-documents.md](contracts/library-documents.md).
