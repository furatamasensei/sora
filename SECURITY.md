# Security policy

## Reporting a vulnerability

Report it privately through GitHub Security Advisories:
<https://github.com/furatamasensei/sora/security/advisories/new>. Do not open a public issue, and do not post details
in a pull request, a discussion or a chat.

A useful report says what the attacker gains, which component it affects (app, core, firmware, web or the release
tooling), the version or commit, and the steps or proof of concept to reproduce it.

## What to expect

- **Acknowledgement** within 3 working days.
- **An assessment** (accepted, or why it is not a vulnerability) within 10 working days.
- **A fix** in a follow-up release, with credit in the release notes unless you ask otherwise.

## Scope

- The Flutter app, the Rust core and host, the ESP32-S3 firmware and the `web/` page in this repository.
- The repository itself: workflows under `.github/`, the husky hooks and the release tooling.
- Out of scope: `.env` files and account credentials on your own machine, third-party services (OpenRouter, Groq,
  Tavily, Google), and vulnerabilities that need a rooted device or physical access to the board's USB port.

## Supported versions

The latest release on `main`. Older versions get fixes only when the issue is severe and the fix is trivial to
backport.
