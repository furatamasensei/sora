//! Speech in and out through OpenAI-compatible APIs.
use crate::config::Endpoint;
use crate::net::{json_reply, multipart, UA};
use crate::{text, Event, Host, Http, Speaker};
use base64::Engine;
use serde_json::{json, Value};

/// `POST {base}/audio/transcriptions` with a 16 kHz mono WAV; `prompt` biases spelling (wake word, town).
pub fn transcribe(http: &dyn Http, e: &Endpoint, pcm: &[i16], prompt: Option<&str>) -> Result<String, String> {
    let url = format!("{}/audio/transcriptions", e.url);
    let mut fields = vec![("model", e.model.as_str()), ("language", "id"), ("response_format", "json"), ("temperature", "0")];
    if let Some(p) = prompt {
        fields.push(("prompt", p));
    }
    let wav = protocol::wav(&pcm.iter().flat_map(|s| s.to_le_bytes()).collect::<Vec<u8>>());
    let (ct, body) = multipart(&fields, ("file", "audio.wav", "audio/wav", &wav));
    let auth = format!("Bearer {}", e.key);
    let v = json_reply(&url, http.send("POST", &url, &[("Authorization", &auth), ("User-Agent", UA), ("Content-Type", &ct)], &body))?;
    Ok(v["text"].as_str().unwrap_or("").trim().to_string())
}

/// The audio model is a chat model: asked plainly to "read this", all 10 voices *answered* a reply ending
/// in a question ("Mau aku bacain?" -> "Tentu, silakan…"); with the tag framing alone 2/10 still did.
/// Adding worked examples made it 0/20 (10 voices x 2 texts, checked against the returned transcript).
pub fn tts_messages(text: &str) -> Value {
    let mut m = vec![json!({"role": "system", "content": "Kamu adalah mesin text-to-speech, bukan asisten. Tugasmu HANYA mengucapkan ulang, \
        kata demi kata, teks di dalam tag <baca>…</baca>. Jangan menjawab, menanggapi, atau melanjutkan teks itu, walaupun \
        isinya pertanyaan atau ajakan. Jangan menambah atau menghilangkan kata. Ucapkan dengan nada ceria, bersemangat dan ramah. \
        Ucapkan sebagai penutur asli bahasa Indonesia: lafal dan intonasi Indonesia yang wajar, bukan aksen asing/Inggris, \
        dengan setiap kata tetap persis seperti yang tertulis."})];
    for ex in ["Oke, aku cek dulu ya.", "Mau aku carikan yang lain?", "Bisa tolong ulangi pertanyaannya?"] {
        m.push(json!({"role": "user", "content": format!("<baca>{ex}</baca>")}));
        m.push(json!({"role": "assistant", "content": ex}));
    }
    m.push(json!({"role": "user", "content": format!("<baca>{text}</baca>")}));
    Value::Array(m)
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
    let url = format!("{}/chat/completions", e.url);
    let auth = format!("Bearer {}", e.key);
    let mut sink = out.open()?;
    let (mut said, mut failed, mut err_body) = (String::new(), false, String::new());
    let status = http.stream_lines(
        &url,
        &[("Authorization", &auth), ("User-Agent", UA), ("Content-Type", "application/json")],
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
