# Sora: your AI assistant

Sora is a personal AI assistant you talk to or type to. She answers in Indonesian (and English, Japanese and
Portuguese), remembers your earlier talks, and does things for you: your agenda, to-dos, notes and money, and
your Google Calendar, Sheets, Docs, Drive and Gmail once you connect them.

It runs on Android and on computers (Windows, macOS, Linux). A web version is on the way.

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
| `app/` | The Flutter app for Android and desktop. It covers the UI, sign-in, the pages, the subscription and the device tools the server asks it to run. |
| `app/lib/features/assistant/engine/` | Sora on the device, shared by phone and desktop: mic and playback, OS echo cancel and noise suppression, VAD, wake word and the owner's voiceprint on ONNX Runtime. |
| `specs/` | Feature specs, written with GitHub Spec Kit. |
| `docs/` | Setup notes: Google Cloud, Play Billing, and resetting to a new-user state. |
| `tools/` | Dev tools: wake-word scoring and a local CI runner. |

Sora's brain is on the Sorarin server: `POST /chat` runs the agent loop and every tool, the same path the web app
uses. An answer that needs the phone itself (an alarm, a call, a message, music, location, the camera) ends the
turn with a device request, the app runs that tool, and the answer continues. The app calls no AI provider
directly.

## Getting started

1. Install Flutter (stable, with the Android targets you build for).
2. Run `npm install` in the repo root once. It installs the commit-message hook (Conventional Commits).
3. Point a dev build at a local Sorarin server with `--dart-define=SORARIN_SERVER=http://127.0.0.1:8080`.
4. Run the app: `cd app && flutter run -d <device>`.

Before any build, read [`AGENTS.md`](AGENTS.md). It holds the build rules for this repo: the arm64-only Android
release build and the Windows build disk rules.

To test sign-in or onboarding as a brand-new user, follow [`docs/reset-state.md`](docs/reset-state.md).

## Contributing

`main` is protected. Work on a branch and open a pull request. Commit messages follow Conventional Commits, and
new features go through Spec Kit (`specs/`). [`AGENTS.md`](AGENTS.md) holds the full working rules.
