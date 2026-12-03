# Contributing

Sora is licensed under the GNU Affero General Public License v3.0 only (see `LICENSE`).

## Setup

Requires Rust (stable), Flutter 3.50.1, Node.js (for the commit hooks), and for the board also ESP-IDF v5.5.5 in
`firmware/.embuild` as described in `AGENTS.md`.

```shell
npm install                 # installs husky's commit-msg hook (commitlint)
cd app && flutter pub get   # app dependencies
cargo build                 # core, host, hub
```

The assistant reads its configuration from `.env` at the repo root; keep that file out of every commit.

## Branches and pull requests

`main` is protected. Nothing lands on it without a pull request:

1. Branch off `main`: `feat/<name>`, `fix/<name>`, `chore/<name>`, `ci/<name>`.
2. Commit in logical steps; the hook enforces Conventional Commits (`feat(app): …`, `fix(core): …`, `ci: …`,
   lowercase subject, body lines at most 100 characters).
3. Run only the tests your change affects, and put the exact commands in the pull request's test plan.
4. Open the pull request against `main` and delete the branch once it is merged.

## Features

A new feature or a significant change starts from its specification, not from code: `.specify/` holds the workflow
(`/speckit-specify` → `/speckit-clarify` → `/speckit-plan` → `/speckit-tasks` → `/speckit-analyze` →
`/speckit-implement`), and each feature keeps its spec, plan and tasks under `specs/<number>-<name>/`. Pull requests
link the spec directory they implement. Small fixes, configuration and documentation skip it.

## Tests

```shell
cargo test -p sora-core --lib <module>::         # Rust: one module, not the whole suite
cargo test -p protocol --test <file>
flutter test app/test/<file>_test.dart            # Flutter: one file
```

Builds on this project are expensive; `AGENTS.md` explains the cargokit patch, the arm64-only release build and why
`target/` is never cleaned. Read it before running a build.

## User-facing strings

Every string the app shows lives in `app/lib/l10n/app_{en,id,ja,pt}.arb`; `en` is the template and carries the
`@description`. Add the key to all four files, then run `flutter gen-l10n` in `app/`. Code reads them through
`context.l10n`, never as a literal.

## Sign-off

Contributions are accepted under AGPL-3.0-only. Sign off every commit to certify you may submit it (the Developer
Certificate of Origin, <https://developercertificate.org/>):

```shell
git commit -s
```

## Conduct and security

`CODE_OF_CONDUCT.md` applies to every space this project uses. Report vulnerabilities privately as described in
`SECURITY.md`, never in an issue.
