//! Voice mode through one Gemini Live session (specs/034): the hub feeds it mic chunks, plays what comes back and
//! turns its events into chat events. The session and the socket live in `sora_core::live`.
use serde_json::Value;
use sora_core::live::{LiveEvent, LiveTicket, Session};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Arc;

pub struct LiveVoice {
    /// The connect runs on its own thread: the TLS handshake must not freeze the hub's poll.
    connecting: Option<Receiver<Result<Session, String>>>,
    session: Option<Session>,
    /// `Ready` seen: only then does audio go out, and a `Closed` means the talk ended instead of a failed start.
    pub ready: bool,
    out: Option<Arc<crate::audio::Output>>,
    cfg: sora_core::Config,
    notify: crate::Notify,
    /// Finished tool calls (id, name, result), waiting to go back to the model.
    results: Receiver<(String, String, String)>,
    results_tx: Sender<(String, String, String)>,
}

impl LiveVoice {
    pub fn start(ticket: LiveTicket, cfg: sora_core::Config, notify: crate::Notify) -> Self {
        let (tx, connecting) = channel();
        let n = notify.clone();
        std::thread::spawn(move || {
            let _ = tx.send(Session::connect(&ticket));
            n();
        });
        let (results_tx, results) = channel();
        Self { connecting: Some(connecting), session: None, ready: false, out: None, cfg, notify, results, results_tx }
    }

    /// New events (a failed connect arrives as `Closed`) and the names of the tools that finished; their results
    /// go to the model here.
    pub fn poll(&mut self) -> (Vec<LiveEvent>, Vec<String>) {
        let mut events = vec![];
        if let Some(rx) = &self.connecting {
            match rx.try_recv() {
                Ok(Ok(s)) => (self.session, self.connecting) = (Some(s), None),
                Ok(Err(e)) => (self.connecting, events) = (None, vec![LiveEvent::Closed(Some(e))]),
                Err(_) => {}
            }
        }
        if let Some(s) = &self.session {
            events.extend(s.events().try_iter());
        }
        let mut names = vec![];
        for (id, name, result) in self.results.try_iter() {
            if let Some(s) = &self.session {
                s.send_tool_result(&id, &name, &result);
            }
            names.push(name);
        }
        (events, names)
    }

    pub fn send_audio(&self, pcm16k: &[i16]) {
        if let (true, Some(s)) = (self.ready, &self.session) {
            s.send_audio(pcm16k);
        }
    }

    /// The model's 24 kHz speech on the speaker (no speaker: the chat text still shows).
    pub fn play(&mut self, pcm24k: &[i16]) {
        if self.out.is_none() {
            self.out = crate::audio::Output::open().ok();
        }
        let bytes: Vec<u8> = pcm24k.iter().flat_map(|s| s.to_le_bytes()).collect();
        crate::assistant::queue_levels(&bytes);
        if let Some(o) = &self.out {
            o.write(&bytes);
        }
    }

    /// The user spoke over the model: what is queued is cut now.
    pub fn cut(&mut self) {
        if let Some(o) = self.out.take() {
            o.close();
        }
        crate::assistant::spoken_reset();
    }

    pub fn tool(&self, id: String, name: String, args: Value) {
        let (cfg, tx, notify) = (self.cfg.clone(), self.results_tx.clone(), self.notify.clone());
        std::thread::spawn(move || {
            let tz = crate::assistant::local_now().map_or(0, |(_, offset, _)| offset / 60);
            let result = sora_core::live::run_tool(&crate::assistant::UreqHttp::new(), &cfg, &name, &args, tz);
            let _ = tx.send((id, name, result));
            notify();
        });
    }
}

impl Drop for LiveVoice {
    fn drop(&mut self) {
        self.cut();
    }
}
