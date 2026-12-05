//! Gemini Live voice session (specs/034): JSON message builders and parser (pure, tested) plus one
//! background thread that owns the websocket. No async runtime: a short read timeout lets the same thread
//! interleave reads and queued writes.

use base64::{engine::general_purpose::STANDARD, Engine as _};
use serde_json::{json, Value};
use std::net::TcpStream;
use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::time::Duration;
use tungstenite::{stream::MaybeTlsStream, Message, WebSocket};

/// Ephemeral token plus the model it was minted for.
pub struct LiveTicket {
    pub token: String,
    pub model: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum LiveEvent {
    Ready,
    /// 24 kHz mono.
    Audio(Vec<i16>),
    /// Chunk of what the user said.
    Heard(String),
    /// Chunk of what the model said.
    Said(String),
    Interrupted,
    TurnDone,
    ToolCall { id: String, name: String, args: Value },
    /// None = normal close, Some(reason) = error or goAway.
    Closed(Option<String>),
}

fn encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

pub fn url(token: &str) -> String {
    format!(
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained?access_token={}",
        encode(token)
    )
}

pub fn setup_msg(model: &str) -> String {
    json!({ "setup": { "model": model } }).to_string()
}

pub fn audio_msg(pcm16k: &[i16]) -> String {
    let bytes: Vec<u8> = pcm16k.iter().flat_map(|s| s.to_le_bytes()).collect();
    json!({ "realtimeInput": { "audio": { "data": STANDARD.encode(bytes), "mimeType": "audio/pcm;rate=16000" } } })
        .to_string()
}

pub fn tool_response_msg(id: &str, name: &str, result: &str) -> String {
    json!({ "toolResponse": { "functionResponses": [{ "id": id, "name": name, "response": { "result": result } }] } })
        .to_string()
}

fn decode_pcm(b64: &str) -> Option<Vec<i16>> {
    let bytes = STANDARD.decode(b64).ok()?;
    Some(bytes.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect())
}

pub fn parse(text: &str) -> Vec<LiveEvent> {
    let Ok(v) = serde_json::from_str::<Value>(text) else { return Vec::new() };
    let mut out = Vec::new();
    if v.get("setupComplete").is_some() {
        out.push(LiveEvent::Ready);
    }
    if let Some(sc) = v.get("serverContent") {
        if let Some(parts) = sc.pointer("/modelTurn/parts").and_then(Value::as_array) {
            for data in parts.iter().filter_map(|p| p.pointer("/inlineData/data").and_then(Value::as_str)) {
                if let Some(pcm) = decode_pcm(data) {
                    out.push(LiveEvent::Audio(pcm));
                }
            }
        }
        if let Some(t) = sc.pointer("/inputTranscription/text").and_then(Value::as_str) {
            out.push(LiveEvent::Heard(t.to_string()));
        }
        if let Some(t) = sc.pointer("/outputTranscription/text").and_then(Value::as_str) {
            out.push(LiveEvent::Said(t.to_string()));
        }
        if sc.get("interrupted").and_then(Value::as_bool) == Some(true) {
            out.push(LiveEvent::Interrupted);
        }
        if sc.get("turnComplete").and_then(Value::as_bool) == Some(true) {
            out.push(LiveEvent::TurnDone);
        }
    }
    if let Some(calls) = v.pointer("/toolCall/functionCalls").and_then(Value::as_array) {
        for c in calls {
            let s = |k: &str| c.get(k).and_then(Value::as_str).unwrap_or_default().to_string();
            out.push(LiveEvent::ToolCall {
                id: s("id"),
                name: s("name"),
                args: c.get("args").cloned().unwrap_or(Value::Null),
            });
        }
    }
    if v.get("goAway").is_some() {
        out.push(LiveEvent::Closed(Some("goAway".into())));
    }
    out
}

/// Runs one Live tool call on the server (`POST /voice/tool`) with the signed-in session; the text goes back to the model
/// (an `ERROR: ...` line when the call itself fails, like the server's own tool errors).
pub fn run_tool(http: &dyn crate::Http, cfg: &crate::config::Config, name: &str, args: &Value, tz_minutes: i32) -> String {
    if crate::finance::finance_url(cfg).is_none() {
        return "ERROR: belum masuk ke akun".into();
    }
    let url = format!("{}/voice/tool", crate::pairing::SERVER);
    let body = json!({ "name": name, "args": args, "tz": tz_minutes });
    match crate::net::post_json(http, &url, &cfg.llm.key, &[], &body) {
        Ok(v) => v["result"].as_str().unwrap_or("ERROR: jawaban server kosong").to_string(),
        Err(e) => format!("ERROR: {e}"),
    }
}

enum Out {
    Text(String),
    Close,
}

pub struct Session {
    tx: Sender<Out>,
    rx: Receiver<LiveEvent>,
}

type Socket = WebSocket<MaybeTlsStream<TcpStream>>;

fn set_read_timeout(ws: &mut Socket, d: Duration) -> Result<(), String> {
    let tcp = match ws.get_mut() {
        MaybeTlsStream::Plain(s) => s,
        MaybeTlsStream::Rustls(s) => s.get_mut(),
        _ => return Err("unsupported stream".into()),
    };
    tcp.set_read_timeout(Some(d)).map_err(|e| e.to_string())
}

impl Session {
    pub fn connect(ticket: &LiveTicket) -> Result<Session, String> {
        let (mut ws, _) = tungstenite::connect(url(&ticket.token)).map_err(|e| e.to_string())?;
        set_read_timeout(&mut ws, Duration::from_millis(30))?;
        ws.send(Message::text(setup_msg(&ticket.model))).map_err(|e| e.to_string())?;
        let (tx, out_rx) = channel::<Out>();
        let (ev_tx, rx) = channel::<LiveEvent>();
        std::thread::spawn(move || {
            let reason = pump(&mut ws, &out_rx, &ev_tx);
            let _ = ev_tx.send(LiveEvent::Closed(reason));
        });
        Ok(Session { tx, rx })
    }

    pub fn send_audio(&self, pcm16k: &[i16]) {
        let _ = self.tx.send(Out::Text(audio_msg(pcm16k)));
    }

    pub fn send_tool_result(&self, id: &str, name: &str, result: &str) {
        let _ = self.tx.send(Out::Text(tool_response_msg(id, name, result)));
    }

    pub fn events(&self) -> &Receiver<LiveEvent> {
        &self.rx
    }

    pub fn close(&self) {
        let _ = self.tx.send(Out::Close);
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.close();
    }
}

/// Runs until the socket ends; the return value is the `Closed` reason.
fn pump(ws: &mut Socket, out_rx: &Receiver<Out>, ev_tx: &Sender<LiveEvent>) -> Option<String> {
    loop {
        loop {
            match out_rx.try_recv() {
                Ok(Out::Text(t)) => {
                    if let Err(e) = ws.send(Message::text(t)) {
                        return Some(e.to_string());
                    }
                }
                Ok(Out::Close) | Err(TryRecvError::Disconnected) => {
                    let _ = ws.close(None);
                    let _ = ws.flush();
                    return None;
                }
                Err(TryRecvError::Empty) => break,
            }
        }
        match ws.read() {
            Ok(Message::Close(_)) => return None,
            Ok(msg @ (Message::Text(_) | Message::Binary(_))) => {
                let Ok(text) = msg.into_text() else { continue };
                for ev in parse(text.as_str()) {
                    // the thread sends the one final Closed itself
                    if let LiveEvent::Closed(reason) = ev {
                        return reason;
                    }
                    if ev_tx.send(ev).is_err() {
                        return None;
                    }
                }
            }
            Ok(_) => {}
            Err(tungstenite::Error::Io(e))
                if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
            Err(tungstenite::Error::ConnectionClosed | tungstenite::Error::AlreadyClosed) => return None,
            Err(e) => return Some(e.to_string()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn url_encodes_token() {
        let u = url("auth_tokens/a b+c");
        assert!(u.starts_with("wss://generativelanguage.googleapis.com/ws/"));
        assert!(u.ends_with("BidiGenerateContentConstrained?access_token=auth_tokens%2Fa%20b%2Bc"));
    }

    #[test]
    fn setup_has_model() {
        let v: Value = serde_json::from_str(&setup_msg("models/x")).unwrap();
        assert_eq!(v["setup"]["model"], "models/x");
    }

    #[test]
    fn audio_roundtrip_little_endian() {
        let pcm = [0i16, 1, -1, 32767, -32768, 258];
        let v: Value = serde_json::from_str(&audio_msg(&pcm)).unwrap();
        let a = &v["realtimeInput"]["audio"];
        assert_eq!(a["mimeType"], "audio/pcm;rate=16000");
        let bytes = STANDARD.decode(a["data"].as_str().unwrap()).unwrap();
        assert_eq!(&bytes[..4], &[0, 0, 1, 0]);
        assert_eq!(decode_pcm(a["data"].as_str().unwrap()).unwrap(), pcm);
    }

    #[test]
    fn tool_response_shape() {
        let v: Value = serde_json::from_str(&tool_response_msg("c1", "add", "42")).unwrap();
        let f = &v["toolResponse"]["functionResponses"][0];
        assert_eq!((f["id"].as_str(), f["name"].as_str(), f["response"]["result"].as_str()), (Some("c1"), Some("add"), Some("42")));
    }

    #[test]
    fn parses_ready_and_unknown() {
        assert_eq!(parse(r#"{"setupComplete":{}}"#), vec![LiveEvent::Ready]);
        assert!(parse(r#"{"usageMetadata":{}}"#).is_empty());
        assert!(parse("not json").is_empty());
    }

    #[test]
    fn parses_server_content() {
        let data = STANDARD.encode([1u8, 0, 255, 255]);
        let msg = format!(
            r#"{{"serverContent":{{"modelTurn":{{"parts":[{{"inlineData":{{"mimeType":"audio/pcm;rate=24000","data":"{data}"}}}}]}},
            "inputTranscription":{{"text":"hi"}},"outputTranscription":{{"text":"halo"}},"interrupted":true,"turnComplete":true}}}}"#
        );
        assert_eq!(
            parse(&msg),
            vec![
                LiveEvent::Audio(vec![1, -1]),
                LiveEvent::Heard("hi".into()),
                LiveEvent::Said("halo".into()),
                LiveEvent::Interrupted,
                LiveEvent::TurnDone,
            ]
        );
    }

    #[test]
    fn parses_tool_call_and_go_away() {
        let msg = r#"{"toolCall":{"functionCalls":[{"id":"c1","name":"add","args":{"a":1}},{"id":"c2","name":"nop"}]}}"#;
        assert_eq!(
            parse(msg),
            vec![
                LiveEvent::ToolCall { id: "c1".into(), name: "add".into(), args: json!({"a":1}) },
                LiveEvent::ToolCall { id: "c2".into(), name: "nop".into(), args: Value::Null },
            ]
        );
        assert_eq!(parse(r#"{"goAway":{"timeLeft":"5s"}}"#), vec![LiveEvent::Closed(Some("goAway".into()))]);
    }
}
