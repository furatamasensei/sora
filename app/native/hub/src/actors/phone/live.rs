//! Gemini Live voice on the phone (specs/034): while a session runs it replaces the VAD, owner check, STT and the agent.
//! The brain thread feeds it the echo-cancelled mic and plays its audio on the speaker stream.
use super::view::with_view;
use super::{audio, chat};
use serde_json::Value;
use sora_core::live::{LiveEvent, LiveTicket, Session};
use sora_core::ureq_http::UreqHttp;
use sora_core::{Config, Sink, Speaker};
use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};

pub(super) enum Step {
    Open,
    /// Closed before it was ready: the existing pipeline takes this voice session.
    Fallback(String),
    /// Closed after it was ready (goAway, network, quota): voice mode ends.
    Ended(String),
}

pub(super) struct Live {
    session: Session,
    ready: bool,
    /// The reply's audio (24 kHz); dropped on an interruption, which clears what is still queued.
    sink: Option<Box<dyn Sink>>,
    heard: String,
    said: String,
    /// The chat's user line and reply bubble of this turn exist.
    started: bool,
    /// Tool results (id, name, text) from the threads that ran them; sent on the brain thread, the session's owner.
    results_tx: Sender<(String, String, String)>,
    results: Receiver<(String, String, String)>,
}

impl Live {
    pub(super) fn start(token: &str, model: &str) -> Result<Live, String> {
        let session = Session::connect(&LiveTicket { token: token.into(), model: model.into() })?;
        let (results_tx, results) = channel();
        Ok(Live { session, ready: false, sink: None, heard: String::new(), said: String::new(), started: false, results_tx, results })
    }

    /// One mic chunk (after AEC): sends it and handles what the session has said since the last one.
    pub(super) fn step(&mut self, chunk: &[i16], cfg: &Config, session_id: &str, tz_minutes: i32) -> Step {
        // audio before the setup is acknowledged would break the protocol; those 100 ms chunks are dropped
        if self.ready {
            self.session.send_audio(chunk);
        }
        while let Ok((id, name, result)) = self.results.try_recv() {
            self.session.send_tool_result(&id, &name, &result);
            with_view(|v| v.activity.clear());
        }
        loop {
            let ev = match self.session.events().try_recv() {
                Ok(e) => e,
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => LiveEvent::Closed(Some("sesi berhenti".into())),
            };
            match ev {
                LiveEvent::Ready => self.ready = true,
                LiveEvent::Audio(pcm) => {
                    if self.sink.is_none() {
                        self.sink = audio::Out.open().ok();
                    }
                    if let Some(s) = self.sink.as_mut() {
                        s.write(&pcm.iter().flat_map(|x| x.to_le_bytes()).collect::<Vec<u8>>());
                    }
                }
                LiveEvent::Heard(t) => self.heard.push_str(&t),
                LiveEvent::Said(t) => {
                    self.begin(session_id);
                    self.said.push_str(&t);
                    chat::part(&self.said);
                }
                LiveEvent::Interrupted => {
                    self.sink = None; // dropping it empties its queue: Sora stops mid-word
                    if self.started {
                        chat::stopped();
                    }
                    (self.said, self.started) = (String::new(), false);
                }
                LiveEvent::TurnDone => {
                    if self.started {
                        chat::done(&self.said);
                    }
                    (self.said, self.started) = (String::new(), false);
                }
                LiveEvent::ToolCall { id, name, args } => self.tool(session_id, id, name, args, cfg, tz_minutes),
                LiveEvent::Closed(reason) => {
                    let reason = reason.unwrap_or_else(|| "ditutup".into());
                    return if self.ready { Step::Ended(reason) } else { Step::Fallback(reason) };
                }
            }
        }
        let lv = audio::level(chunk);
        let busy = self.started;
        // shortcut: no VAD while Live runs, so "speaking" is the mic level over a fixed bar
        with_view(|v| {
            (v.mic_level, v.mic_speaking) = (lv, lv > 0.3);
            v.listen = if busy { "busy" } else { "awake" }.into();
        });
        Step::Open
    }

    /// The user's line and Sora's empty reply appear when she first speaks or uses a tool.
    fn begin(&mut self, session_id: &str) {
        if self.started {
            return;
        }
        self.started = true;
        chat::follow(session_id);
        chat::hold(false);
        chat::user(self.heard.trim());
        self.heard.clear();
    }

    fn tool(&mut self, session_id: &str, id: String, name: String, args: Value, cfg: &Config, tz_minutes: i32) {
        self.begin(session_id);
        chat::tool(&name);
        let act = sora_core::agent::activity(&name);
        chat::activity(act);
        with_view(|v| v.activity = act.into());
        let (cfg, tx) = (cfg.clone(), self.results_tx.clone());
        std::thread::spawn(move || {
            let r = sora_core::live::run_tool(&UreqHttp::new(), &cfg, &name, &args, tz_minutes);
            let _ = tx.send((id, name, r));
        });
    }
}
