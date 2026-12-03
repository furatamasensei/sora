//! The chat page's events (`ChatEvent`, contract: specs/003-chat-composer/contracts/chat-signals.md): every turn of the
//! app's conversation, typed or spoken, and the reply as it is written. The assistant card's own talk is not the
//! app's conversation: nothing is sent while the card is open.
use super::ASSIST;
use crate::signals::ChatEvent;
use rinf::RustSignal;
use std::sync::atomic::Ordering;
use std::sync::Mutex;

#[derive(Default)]
struct State {
    session: String,
    /// The next message number in this conversation.
    next: u32,
    /// The reply being written now (its message number), and its text as Sora shows it.
    reply: u32,
    shown: String,
    /// Voice mode: the reply's text waits for her voice (`reveal`) instead of appearing as it is written.
    hold: bool,
}

static STATE: Mutex<Option<State>> = Mutex::new(None);

fn send(kind: &str, id: u32, text: &str, turns: &str) {
    if ASSIST.load(Ordering::SeqCst) {
        return;
    }
    let session = STATE.lock().unwrap_or_else(|e| e.into_inner()).as_ref().map(|s| s.session.clone()).unwrap_or_default();
    ChatEvent { kind: kind.into(), session, id, text: text.into(), turns: turns.into() }.send_signal_to_dart();
}

fn with<R>(f: impl FnOnce(&mut State) -> R) -> R {
    f(STATE.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_with(State::default))
}

/// A conversation became the app's current one (new: `turns` = "[]"; opened: its messages as JSON).
pub(super) fn session(id: &str, turns: &serde_json::Value) {
    let n = turns.as_array().map_or(0, Vec::len) as u32;
    with(|s| *s = State { session: id.into(), next: n, ..Default::default() });
    send("session", 0, "", &turns.to_string());
}

/// Sora changed the account's `what` ("finance": a debt) on the server: the app reloads it (a debt's due-date reminder
/// is scheduled from it). Sent even while the assistant card is open, which can record debts too.
pub(super) fn changed(what: &str) {
    ChatEvent { kind: "changed".into(), session: String::new(), id: 0, text: what.into(), turns: String::new() }.send_signal_to_dart();
}

/// The conversation's title (made after the first answer, or the stored one when opened).
pub(super) fn title(t: &str) {
    send("title", 0, t, "");
}

/// Keeps the app's conversation id in step with the agent (a turn may start one).
pub(super) fn follow(id: &str) {
    with(|s| {
        if s.session != id {
            *s = State { session: id.into(), ..Default::default() };
        }
    });
}

/// The user's words (typed or heard), and Sora starting her reply.
pub(super) fn user(text: &str) {
    let (u, r) = with(|s| {
        let u = s.next;
        s.next += 2;
        s.reply = u + 1;
        s.shown.clear();
        (u, u + 1)
    });
    send("user", u, text, "");
    send("start", r, "", "");
}

/// The reply so far.
pub(super) fn part(text: &str) {
    let (r, hold) = with(|s| {
        s.shown = text.to_string();
        (s.reply, s.hold)
    });
    if !hold {
        send("part", r, text, "");
    }
}

/// Voice mode: the reply's text appears as she says it (`reveal`), not as it is written.
pub(super) fn hold(on: bool) {
    with(|s| s.hold = on);
}

/// The reply as shown so far (the whole text once written).
pub(super) fn shown_now() -> String {
    with(|s| s.shown.clone())
}

/// The reply as far as she has said it (voice mode, see `hold`).
pub(super) fn reveal(text: &str) {
    send("part", with(|s| s.reply), text, "");
}


/// The reply as finally shown (vault-restored), from `Event::Reply`.
pub(super) fn shown(text: &str) {
    with(|s| s.shown = text.to_string());
}

/// The name of a tool Sora just used ("cari_web"), for the app's usage analytics; never its arguments.
pub(super) fn tool(name: &str) {
    send("tool", with(|s| s.reply), name, "");
}

/// What Sora is doing before any text ("activity.web_search", a code the app translates).
pub(super) fn activity(text: &str) {
    send("activity", with(|s| s.reply), text, "");
}

/// The reply finished; `saved` = its stored form (secrets as `[rahasia]`), the only text feedback may send.
pub(super) fn done(saved: &str) {
    let (r, t) = with(|s| (s.reply, s.shown.clone()));
    send("done", r, &t, saved);
}

pub(super) fn stopped() {
    let (r, t) = with(|s| (s.reply, s.shown.clone()));
    send("stopped", r, &t, "");
}

/// A turn that failed: a code the app shows in the user's language (never the technical error), with the account's
/// subscription or quota when the server refused it for that.
pub(super) fn failed(err: &str) {
    let code = sora_core::net::refusal_code(err).unwrap_or_else(|| "error.chatFailed".into());
    send("failed", with(|s| s.reply), &code, "");
}

/// Text mode or voice mode, as the hub sees it (voice mode ends on its own when the talk does).
pub(super) fn mode(voice: bool) {
    send("mode", 0, if voice { "voice" } else { "text" }, "");
}

