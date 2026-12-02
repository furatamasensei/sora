//! Speech in and out through OpenAI-compatible APIs.
use crate::config::Endpoint;
use crate::net::{json_reply, multipart, UA};
use crate::{text, Event, Host, Http, Speaker};
use base64::Engine;
use serde_json::{json, Value};

/// `POST {base}/audio/transcriptions` with a 16 kHz mono WAV; `prompt` biases spelling (wake word, town).
pub fn transcribe(http: &dyn Http, e: &Endpoint, pcm: &[i16], prompt: Option<&str>) -> Result<String, String> {
    transcribe_scored(http, e, pcm, prompt).map(|(t, ..)| t)
}

/// `transcribe`, plus Whisper's own confidence: the highest `no_speech_prob` and lowest `avg_logprob` over the
/// segments (None when the provider gives no segments), to tell made-up text on noise from heard words, and the
/// language Whisper heard. No language is set: forced to Indonesian, Whisper translated English speech.
pub fn transcribe_scored(http: &dyn Http, e: &Endpoint, pcm: &[i16], prompt: Option<&str>) -> Result<(String, Option<(f32, f32)>, String), String> {
    let url = format!("{}/audio/transcriptions", e.url);
    let mut fields = vec![("model", e.model.as_str()), ("response_format", "verbose_json"), ("temperature", "0")];
    if let Some(p) = prompt {
        fields.push(("prompt", p));
    }
    let wav = protocol::wav(&pcm.iter().flat_map(|s| s.to_le_bytes()).collect::<Vec<u8>>());
    let (ct, body) = multipart(&fields, ("file", "audio.wav", "audio/wav", &wav));
    let auth = format!("Bearer {}", e.key);
    let v = json_reply(&url, http.send("POST", &url, &[("Authorization", &auth), ("User-Agent", UA), ("Accept", "application/json"), ("Content-Type", &ct)], &body))?;
    Ok((v["text"].as_str().unwrap_or("").trim().to_string(), scores(&v), v["language"].as_str().unwrap_or("").to_string()))
}

fn scores(v: &Value) -> Option<(f32, f32)> {
    let segs = v["segments"].as_array().filter(|s| !s.is_empty())?;
    let f = |s: &Value, k: &str| s[k].as_f64().unwrap_or(0.0) as f32;
    Some((segs.iter().map(|s| f(s, "no_speech_prob")).fold(0.0, f32::max), segs.iter().map(|s| f(s, "avg_logprob")).fold(0.0, f32::min)))
}

/// `POST {base}/audio/transcriptions` with an audio file as it is (mp3, m4a, ogg, wav, webm…). `verbose_json`: its
/// `duration` is what the Sorarin server charges the account for.
pub fn transcribe_file(http: &dyn Http, e: &Endpoint, bytes: &[u8], filename: &str, mime: &str) -> Result<String, String> {
    let url = format!("{}/audio/transcriptions", e.url);
    let fields = [("model", e.model.as_str()), ("response_format", "verbose_json"), ("temperature", "0")];
    let (ct, body) = multipart(&fields, ("file", filename, mime, bytes));
    let auth = format!("Bearer {}", e.key);
    let v = json_reply(&url, http.send("POST", &url, &[("Authorization", &auth), ("User-Agent", UA), ("Accept", "application/json"), ("Content-Type", &ct)], &body))?;
    Ok(v["text"].as_str().unwrap_or("").trim().to_string())
}

/// The audio model is a chat model: asked plainly to "read this", all 10 voices *answered* a reply ending
/// in a question ("Mau aku bacain?" -> "Tentu, silakan…"); with the tag framing alone 2/10 still did.
/// Examples of questions to read as-is fixed that. They live in the system prompt, not as fake user/assistant
/// turns (those showed up in provider logs as a conversation that never happened, and the model sometimes spoke
/// them): measured 3/32 transcripts off by a word vs 2/32 with the fake turns, 7/32 with no examples at all.
/// Leave `temperature` at its default: at 0 the model kept emitting silence after the text, up to 16384 tokens.
pub fn tts_messages(text: &str) -> Value {
    json!([
        {"role": "system", "content": "Kamu adalah mesin text-to-speech, bukan asisten. Tugasmu HANYA mengucapkan ulang, \
            kata demi kata, teks di dalam tag <baca>…</baca>. Jangan menjawab, menanggapi, atau melanjutkan teks itu, walaupun \
            isinya pertanyaan atau ajakan. Jangan menambah atau menghilangkan kata. Ucapkan dengan nada ceria, bersemangat dan ramah. \
            Ucapkan sebagai penutur asli bahasa Indonesia: lafal dan intonasi Indonesia yang wajar, bukan aksen asing/Inggris, \
            dengan setiap kata tetap persis seperti yang tertulis. Walaupun teksnya pertanyaan atau tawaran, misalnya \
            \"Mau aku carikan yang lain?\" atau \"Bisa tolong ulangi pertanyaannya?\", ucapkan persis kalimat itu saja: jangan \
            menjawabnya, jangan menambah pembuka seperti \"Baik\" atau \"Tentu\", dan jangan mengucapkan tagnya."},
        {"role": "user", "content": format!("<baca>{text}</baca>")},
    ])
}

/// Speaks `text` on `out`; failures only go to the log, since the reply is already shown/known.
pub fn say(http: &dyn Http, host: &dyn Host, out: &dyn Speaker, e: &Endpoint, voice: &str, reply: &str) {
    if let Err(err) = speak(http, host, out, e, voice, reply) {
        host.event(Event::Log(format!("suara gagal: {err}")));
    }
}

/// The audio model streams 24 kHz PCM, forwarded to the speaker as it arrives so playback starts after
/// ~1.5 s instead of after the whole clip. Stops (and silences the speaker) once the host is cancelled.
fn speak(http: &dyn Http, host: &dyn Host, out: &dyn Speaker, e: &Endpoint, voice: &str, reply: &str) -> Result<(), String> {
    let text = text::plain_for_speech(reply);
    if text.is_empty() {
        return Ok(());
    }
    let body = json!({
        "model": e.model, "modalities": ["text", "audio"], "audio": {"voice": voice, "format": "pcm16"}, "stream": true,
        "usage": {"include": true},
        "messages": tts_messages(&text),
    });
    if let Some(m) = body["messages"].as_array() {
        for l in crate::agent::request_lines("TTS", &e.model, m) {
            host.event(Event::Log(l));
        }
    }
    let url = format!("{}/chat/completions", e.url);
    let auth = format!("Bearer {}", e.key);
    let mut sink = out.open()?;
    let (mut said, mut failed, mut err_body) = (String::new(), false, String::new());
    let status = http.stream_lines(
        &url,
        &[("Authorization", &auth), ("User-Agent", UA), ("Content-Type", "application/json"), ("Accept", "application/json")],
        body.to_string().as_bytes(),
        &mut |line| {
            if host.cancelled() {
                return false;
            }
            let Some(data) = line.strip_prefix("data:") else {
                err_body.push_str(line);
                return true;
            };
            let Ok(v) = serde_json::from_str::<Value>(data.trim()) else { return true }; // "[DONE]" etc.
            if let Some(usd) = v["usage"]["cost"].as_f64() {
                host.event(Event::Usage { usd, searches: 0 });
            }
            said += v["choices"][0]["delta"]["audio"]["transcript"].as_str().unwrap_or("");
            if let Some(b64) = v["choices"][0]["delta"]["audio"]["data"].as_str() {
                match base64::engine::general_purpose::STANDARD.decode(b64) {
                    Ok(pcm) if sink.write(&pcm) => {}
                    _ => {
                        failed = true;
                        return false;
                    }
                }
            }
            true
        },
    )?;
    if !(200..300).contains(&status) {
        return Err(format!("{url} → HTTP {status}: {}", err_body.chars().take(300).collect::<String>()));
    }
    let norm = |s: &str| s.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect::<String>();
    if !host.cancelled() && !failed && !said.is_empty() && norm(&said) != norm(&text) {
        host.event(Event::Log(format!("⚠ suara menyimpang dari teks: «{said}»")));
    }
    sink.finish(&|| host.cancelled());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_audio_file_asks_for_its_length_so_the_server_can_charge_it() {
        struct Seen(std::sync::Mutex<String>);
        impl Http for Seen {
            fn send(&self, _: &str, _: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
                *self.0.lock().unwrap() = String::from_utf8_lossy(body).into_owned();
                Ok((200, br#"{"text":" halo ","duration":12.5}"#.to_vec()))
            }
            fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
                unreachable!()
            }
        }
        let net = Seen(Default::default());
        let e = Endpoint { provider: "GROQ".into(), url: "https://g".into(), key: "k".into(), model: "whisper-large-v3".into() };
        assert_eq!(transcribe_file(&net, &e, b"ID3", "a.mp3", "audio/mpeg").unwrap(), "halo");
        assert!(net.0.lock().unwrap().contains("verbose_json"));
    }

    #[test]
    fn scores_take_the_least_sure_segment() {
        let v = json!({"text": "a b", "segments": [{"no_speech_prob": 0.1, "avg_logprob": -0.2}, {"no_speech_prob": 0.7, "avg_logprob": -1.3}]});
        assert_eq!(scores(&v), Some((0.7, -1.3)));
        assert_eq!(scores(&json!({"text": "a"})), None);
    }

    /// Only the instructions and the text to read: no made-up turns in the request (or the provider's log).
    #[test]
    fn tts_request_is_system_plus_text() {
        let m = tts_messages("Mau aku bacain?");
        let roles: Vec<&str> = m.as_array().unwrap().iter().map(|x| x["role"].as_str().unwrap()).collect();
        assert_eq!(roles, ["system", "user"]);
        assert_eq!(m[1]["content"], "<baca>Mau aku bacain?</baca>");
        let sys = m[0]["content"].as_str().unwrap();
        assert!(sys.contains("\"Bisa tolong ulangi pertanyaannya?\", ucapkan persis kalimat itu saja") && !sys.contains("  "), "{sys}");
    }
}
