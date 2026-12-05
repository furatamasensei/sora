//! Owns the [`Hub`] on its own thread: applies UI commands, polls, and sends `UiView` snapshots.
use crate::signals::{ChatEvent, ChatPiece, ChatSend, PhonePlay, PhotoBlob, UiCommand, UiView, VoiceprintSaved};
use rinf::{DartSignal, DartSignalBinary, RustSignal, RustSignalBinary};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::sync::mpsc;
use std::time::{Duration, Instant};
use sora_host::hub::{ChatKind, Hub, ListenView, View};

enum Msg {
    Cmd(UiCommand),
    /// A chat message with an attachment (text, name, mime, bytes).
    Send(String, String, String, Vec<u8>),
    Wake,
}

/// Bumped by every `start`; a hub thread from an older start stops.
static GEN: AtomicU32 = AtomicU32::new(0);
static HUB: Mutex<Option<std::thread::JoinHandle<()>>> = Mutex::new(None);

pub fn start() {
    // A Flutter hot restart reruns `main` while the previous hub still owns the mic: stop it and wait
    // until it is closed before opening a new one.
    let generation = GEN.fetch_add(1, Ordering::SeqCst) + 1;
    if let Some(old) = HUB.lock().unwrap().take() {
        let _ = old.join();
    }
    let (tx, rx) = mpsc::channel::<Msg>();
    let wake = tx.clone();
    let send_tx = tx.clone();
    tokio::spawn(async move {
        let receiver = UiCommand::get_dart_signal_receiver();
        while let Some(pack) = receiver.recv().await {
            let _ = tx.send(Msg::Cmd(pack.message));
        }
    });
    tokio::spawn(async move {
        let receiver = ChatSend::get_dart_signal_receiver();
        while let Some(p) = receiver.recv().await {
            let s = p.message;
            let _ = send_tx.send(Msg::Send(s.text, s.name, s.mime, p.binary));
        }
    });
    // Onboarding clips (the same signal the phone plays them with), straight to the speaker.
    tokio::spawn(async move {
        let receiver = PhonePlay::get_dart_signal_receiver();
        while let Some(pack) = receiver.recv().await {
            if GEN.load(Ordering::SeqCst) != generation {
                return; // a hot restart's newer start owns playback
            }
            sora_host::assistant::play_clip(pack.binary);
        }
    });
    *HUB.lock().unwrap() = Some(std::thread::spawn(move || {
        let mut hub = Hub::new(Arc::new(move || {
            let _ = wake.send(Msg::Wake);
        }));
        let (mut sent_photos, mut last_view) = (Vec::<u32>::new(), Instant::now());
        let mut sent_voice = 0u32;
        loop {
            match rx.recv_timeout(Duration::from_millis(30)) {
                Ok(Msg::Cmd(c)) => apply(&mut hub, c),
                Ok(Msg::Send(text, name, mime, bytes)) => {
                    if !name.is_empty() {
                        hub.attach(name, mime, bytes);
                    }
                    hub.send_text(text);
                }
                Ok(Msg::Wake) | Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(mpsc::RecvTimeoutError::Disconnected) => return,
            }
            if GEN.load(Ordering::SeqCst) != generation {
                return;
            }
            hub.poll();
            // the chat page's events go out as they happen, not with the 100 ms snapshot
            for e in hub.take_chat() {
                ChatEvent { kind: e.kind.into(), session: e.session, id: e.id, text: e.text, turns: e.turns }.send_signal_to_dart();
            }
            if last_view.elapsed() < Duration::from_millis(100) {
                continue;
            }
            last_view = Instant::now();
            let v = hub.view();
            // Photos go once each, keyed by their chat position (a reset chat starts over).
            sent_photos.retain(|&id| (id as usize) <= v.chat.len());
            for (i, c) in v.chat.iter().enumerate() {
                let id = i as u32 + 1;
                if let (Some(jpeg), false) = (&c.photo, sent_photos.contains(&id)) {
                    sent_photos.push(id);
                    PhotoBlob { id }.send_signal_to_dart(jpeg.to_vec());
                }
            }
            // only saves made here (never the one loaded at start: a stale copy must not overwrite the account's)
            if v.ai.voice_saved != sent_voice {
                sent_voice = v.ai.voice_saved;
                let json = sora_host::speaker::load_voiceprint().map(|p| p.to_json()).unwrap_or_default();
                VoiceprintSaved { json }.send_signal_to_dart();
            }
            snapshot(&v).send_signal_to_dart();
        }
    }));
}

fn apply(hub: &mut Hub, c: UiCommand) {
    match c {
        UiCommand::ClearNotice => hub.clear_notice(),
        UiCommand::SendText { text } => hub.send_text(text),
        UiCommand::ResetChat => hub.reset_chat(),
        UiCommand::SetSpeak { on } => hub.set_speak(on),
        UiCommand::StartEnroll => hub.start_enroll(),
        UiCommand::ForgetVoice => hub.forget_voice(),
        UiCommand::SetThreshold { value } => hub.set_threshold(value),
        UiCommand::SetVoiceprint { json } => hub.set_voiceprint(&json),
        UiCommand::ReloadEnv => hub.reload_env(),
        // the phone's provider settings (all through the Sorarin server), later lines win: the session's keys
        UiCommand::UseMic { name } => hub.use_mic(name),
        UiCommand::KeepMic => hub.keep_mic(),
        UiCommand::OpenSession { id } => hub.open_session(id),
        UiCommand::Voice { on, live_token, live_model } => hub.voice_live(on, live_token, live_model),
        UiCommand::Speak { text } => hub.speak(text),
        UiCommand::Stop => hub.stop(),
        UiCommand::Session { keys } => hub.set_session_env(format!("{}
{keys}", sora_core::pairing::on_server(include_str!("../../phone.env")))),
    }
}

/// A code plus `|`-separated arguments; the app's `nativeText` turns it into the user's language
/// (`app/lib/l10n/native_text.dart`). Never display text: the hub does not know the app's language.
fn snapshot(v: &View) -> UiView {
    let a = &v.ai;
    let listen_text = match a.listen {
        ListenView::Idle => format!("listen.idle|{}", a.wake),
        ListenView::Checking => "listen.checking".into(),
        ListenView::Awake => "listen.awake".into(),
        ListenView::Busy => format!("listen.busy|{}", a.status.clone().unwrap_or_default()),
    };
    UiView {
        mics: v.devices.mics.clone(),
        speakers: v.devices.speakers.clone(),
        cameras: v.devices.cameras.clone(),
        ai_missing: a.missing.clone(),
        env_path: a.env_path.clone(),
        listen: format!("{:?}", a.listen).to_lowercase(),
        listen_text,
        wake: a.wake.clone(),
        providers: a.providers.clone(),
        cost_text: format!("cost|{:.4}|{:.0}|{}", a.usd, a.usd * 16_500.0, a.searches),
        has_tts: a.speak.is_some(),
        speak: a.speak.unwrap_or(false),
        voice: a.voice.unwrap_or(-1.0),
        enroll_step: a.enroll.as_ref().map_or(0, |e| e.0 as u32),
        enroll_total: a.enroll.as_ref().map_or(0, |e| e.1 as u32),
        enroll_line: a.enroll.as_ref().map(|e| e.2.clone()).unwrap_or_default(),
        chat: v
            .chat
            .iter()
            .enumerate()
            .map(|(i, c)| ChatPiece {
                kind: match c.kind {
                    ChatKind::User => "user",
                    ChatKind::Tool => "tool",
                    ChatKind::Photo => "photo",
                    ChatKind::Bot => "bot",
                    ChatKind::Error => "error",
                }
                .into(),
                text: c.text.clone(),
                photo: if c.photo.is_some() { i as u32 + 1 } else { 0 },
            })
            .collect(),
        mic_speaking: v.mic.speaking,
        mic_level: v.mic.level,
        mic_voice: v.mic.voice,
        mic_rms: v.mic.rms,
        wave: v.mic.wave.clone(),
        log: v.log.clone(),
        notice: v.notice.clone().unwrap_or_default(),
        heard: v.heard.clone(),
        heard_id: v.heard_id,
        speak_level: v.speak_level,
        activity: v.ai.status.clone().unwrap_or_default(),
        reply: v.chat.iter().rev().find(|c| matches!(c.kind, ChatKind::Bot)).map(|c| c.text.clone()).unwrap_or_default(),
        mic_dead: v.mic_suggest.as_ref().map(|m| m.0.clone()).unwrap_or_default(),
        mic_offer: v.mic_suggest.as_ref().map(|m| m.1.clone()).unwrap_or_default(),
    }
}
