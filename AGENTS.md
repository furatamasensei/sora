# Agent notes

- To test sign-in, pairing, or onboarding as a brand-new user, follow `docs/reset-state.md` exactly. It covers
  Android app data, desktop preferences + keyring, the board's NVS partition, and deleting the account's server
  settings (an existing voiceprint otherwise skips the onboarding voice step). Back up first; the doc includes
  restore commands.
- `main` is protected: commit on a branch, open a PR, merge through it. No direct pushes.
- Scope checks while working: `agent-test`, `rtk tsc`, scoped lint. No full builds or suites from subagents.
