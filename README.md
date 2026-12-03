# Sora: your AI assistant

Sora is a personal AI assistant you talk to or type to. She answers in Indonesian (and English, Japanese and
Portuguese), remembers your earlier talks, and does things for you: your agenda, to-dos, notes and money, and
your Google Calendar, Sheets, Docs, Drive and Gmail once you connect them.

It runs on Android and on computers (Windows, macOS, Linux). A web version is on the way. Your account, data and
every AI call go through the Sorarin server, a separate repository.

## What Sora does

- **Chat and voice.** Type, or say the wake word and talk. Sora answers out loud, and the text keeps pace with
  her voice. She only listens to the voice you enrolled.
- **Your day.** She handles the agenda (two-way sync with Google Calendar), to-do lists with due dates and
  subtasks, notes with folders and images, and finance: transactions, budgets, debts and reminders.
- **Google Workspace.** Before she changes a file or sends anything, she shows you a plan card and waits for
  your OK. Sheets open inside the chat.
- **Memory of past talks.** Every conversation is saved to your account, so any device can pick up from an
  earlier one ("tadi kita ngomongin apa?").
- **Subscription.** The quota comes with a Google Play subscription.

## Repository

| Path | What it is |
|------|------------|
| `app/` | The Flutter app for Android and desktop. It covers the UI, sign-in, the pages and the subscription. |
| `app/native/hub/` | The Rust side of the app, bridged with rinf. It runs Sora on the device: mic, wake word, voice match, speech and playback. |
| `core/` | **sora-core**, Sora's brain. It holds the agent loop, tools, prompts, wake word, VAD, and the STT and TTS provider adapters. Platform pieces come in through the `Http` and `Host` traits. |
| `host/` | Desktop audio and devices for the computer app (capture, denoise, speaker). |
| `web/` | The website: landing page and privacy policy. |
| `specs/` | Feature specs, written with GitHub Spec Kit. |
| `docs/` | Setup notes: Google Cloud, Play Billing, and resetting to a new-user state. |
| `tools/` | Dev tools: wake-word scoring and a local CI runner. |

The ESP32 glasses firmware and its wire protocol live in the private `furatamasensei/sora-glasses` repo.

## Getting started

1. Install Flutter and Rust (stable, with the Android targets you build for).
2. Run `npm install` in the repo root once. It installs the commit-message hook (Conventional Commits).
3. Put the provider settings in `.env` at the repo root. Point a dev build at a local Sorarin server with
   `--dart-define=SORARIN_SERVER=http://127.0.0.1:8080`.
4. Run the app: `cd app && flutter run -d <device>`.

Before any build, read [`AGENTS.md`](AGENTS.md). It holds the build rules for this repo: the cargokit patch, the
arm64-only Android builds and the Windows environment. Skipping them costs a 25-minute rebuild.

To check the brain on its own against real providers:

```sh
cargo run -p sora-core --example ask -- "jadwalku hari ini apa?"
```

To test sign-in or onboarding as a brand-new user, follow [`docs/reset-state.md`](docs/reset-state.md).

## Contributing

`main` is protected. Work on a branch and open a pull request. Commit messages follow Conventional Commits, and
new features go through Spec Kit (`specs/`). [`AGENTS.md`](AGENTS.md) holds the full working rules.
