# Quickstart

1. Server: `cargo test -p sorarin-server --lib integrations::` and `--test integrations_tests` (forms and picker cases) pass.
2. Core: `cargo test -p sora-core --lib integrations::` passes (forms specs, plan check).
3. App: connect Forms on the Integrations page; ask Sora "buatkan kuisioner kepuasan pelanggan 3 pertanyaan", confirm, open the respondent link in a browser, submit; ask "berapa yang sudah jawab?" → 1.
4. App: on the Drive page tap "Pilih dari Drive", choose an existing Google Doc, return; ask Sora to summarise it, then to add a line; confirm; see the line in the original doc.
