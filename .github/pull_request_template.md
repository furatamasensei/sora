## Summary

<!-- What changes, and why. One paragraph; the diff shows the rest. -->

## Linked

<!-- Spec Kit feature directory or issue this closes: specs/00X-name, or "Closes #123", or "Not applicable: <why>" -->

## Test plan

<!-- One bullet per command you ran, with its result; then each check you did not run, and why. Affected tests only. -->

- `flutter test app/test/<file>` — passed: <what it showed>
- Not run: <check> — <why>

## Screenshots

<!-- UI changes only: before and after. Delete this section otherwise. -->

## Checklist

- [ ] Branch off `main`, Conventional Commits (`feat(app): …`, `fix(core): …`), no direct push
- [ ] Only the tests affected by this change were run, and they pass
- [ ] New user-facing strings are in all four `app/lib/l10n/app_{en,id,ja,pt}.arb` files, and `flutter gen-l10n` was run
- [ ] No secrets, `.env` files, keys or personal data in the diff
- [ ] No `Dirty` rebuild in a second cargo run (see AGENTS.md), no `target/` clean
