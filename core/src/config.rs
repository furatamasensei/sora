//! Provider configuration from `KEY=value` lines (`.env` on PCs, the app's own settings on phones).
//!
//! Providers are adapters by naming convention, not code: for `LLM_PROVIDER=OPENROUTER` the app reads
//! `OPENROUTER_BASE_URL`, `OPENROUTER_API_KEY`, `OPENROUTER_MODEL` (and `<P>_STT_MODEL` /
//! `<P>_TTS_MODEL` when used as `STT_PROVIDER` / `TTS_PROVIDER`). Any OpenAI-compatible service works by
//! adding those lines.
use std::collections::HashMap;

/// An OpenAI-compatible API.
#[derive(Clone, Debug, PartialEq)]
pub struct Endpoint {
    pub provider: String,
    pub url: String,
    pub key: String,
    pub model: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Stt {
    /// whisper.cpp on the device (`STT_PROVIDER=LOCAL`, `WHISPER_MODEL=path`); PCs only.
    Local(String),
    /// `POST {base}/audio/transcriptions` (Groq, OpenAI, …).
    Api(Endpoint),
}

#[derive(Clone, Debug, PartialEq)]
pub struct Config {
    pub llm: Endpoint,
    pub stt: Stt,
    pub tavily: String,
    /// `TAVILY_BASE_URL`, default Tavily itself; the phone points it at the Sorarin server.
    pub tavily_url: String,
    /// `LOKASI`, optional: a fixed town for a device without GPS (the laptop). The phone uses the
    /// user's position instead.
    pub lokasi: Option<String>,
    pub wake: String,
    /// Spoken replies: `TTS_PROVIDER=<P>` (or NONE) with `<P>_TTS_MODEL`, an audio-output chat model
    /// (OpenAI gpt-audio family, via OpenRouter or OpenAI), and `TTS_VOICE`.
    pub tts: Option<Endpoint>,
    pub voice: String,
}

/// Parses `KEY=value` lines. Err = names of the variables that are missing or empty: the assistant
/// must not start half-configured.
pub fn parse_config(text: &str) -> Result<Config, Vec<String>> {
    let vars: HashMap<&str, &str> = text
        .lines()
        .filter(|l| !l.trim_start().starts_with('#'))
        .filter_map(|l| l.split_once('='))
        .map(|(k, v)| (k.trim(), v.trim().trim_matches('"')))
        .collect();
    let mut missing = vec![];
    let mut get = |k: &str| match vars.get(k).copied().filter(|v| !v.is_empty()) {
        Some(v) => v.to_string(),
        None => {
            missing.push(k.to_string());
            String::new()
        }
    };
    let endpoint = |provider: String, model_var: &str, get: &mut dyn FnMut(&str) -> String| Endpoint {
        url: get(&format!("{provider}_BASE_URL")).trim_end_matches('/').into(),
        key: get(&format!("{provider}_API_KEY")),
        model: get(&format!("{provider}_{model_var}")),
        provider,
    };
    let llm_provider = get("LLM_PROVIDER").to_uppercase();
    let llm = if llm_provider.is_empty() { None } else { Some(endpoint(llm_provider, "MODEL", &mut get)) };
    let stt_provider = get("STT_PROVIDER").to_uppercase();
    let stt = match stt_provider.as_str() {
        "" => None,
        "LOCAL" => Some(Stt::Local(get("WHISPER_MODEL"))),
        _ => Some(Stt::Api(endpoint(stt_provider, "STT_MODEL", &mut get))),
    };
    let (tavily, wake) = (get("TAVILY_API_KEY"), get("WAKE_WORD"));
    let lokasi = vars.get("LOKASI").filter(|v| !v.is_empty()).map(|v| v.to_string());
    let tts_provider = vars.get("TTS_PROVIDER").map(|v| v.to_uppercase()).unwrap_or_default();
    let tts = match tts_provider.as_str() {
        "" | "NONE" => None,
        _ => Some(endpoint(tts_provider, "TTS_MODEL", &mut get)),
    };
    let tavily_url = vars.get("TAVILY_BASE_URL").filter(|v| !v.is_empty()).unwrap_or(&"https://api.tavily.com").trim_end_matches('/').to_string();
    let voice = vars.get("TTS_VOICE").filter(|v| !v.is_empty()).unwrap_or(&"alloy").to_string();
    match (llm, stt) {
        (Some(llm), Some(stt)) if missing.is_empty() => Ok(Config { llm, stt, tavily, tavily_url, lokasi, wake, tts, voice }),
        _ => Err(missing),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn provider_is_picked_by_prefix() {
        let base = "LLM_PROVIDER=openrouter\nOPENROUTER_BASE_URL=https://openrouter.ai/api/v1/\nOPENROUTER_API_KEY=k1\n\
                    OPENROUTER_MODEL=m1\nTAVILY_API_KEY=t\nLOKASI=Sukamaju\nWAKE_WORD=sora\n";
        let c = parse_config(&format!("{base}STT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g/v1\nGROQ_API_KEY=k2\nGROQ_STT_MODEL=whisper-large-v3\n")).unwrap();
        assert_eq!((c.llm.provider.as_str(), c.llm.url.as_str(), c.llm.model.as_str()), ("OPENROUTER", "https://openrouter.ai/api/v1", "m1"));
        assert!(matches!(&c.stt, Stt::Api(e) if e.model == "whisper-large-v3" && e.key == "k2"));
        assert!(c.tts.is_none()); // TTS is optional
        // Unused providers' keys may stay empty; the selected one's may not.
        let e = parse_config(&format!("{base}STT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g/v1\nGROQ_API_KEY=\nOPENCODE_API_KEY=\n")).unwrap_err();
        assert_eq!(e, ["GROQ_API_KEY", "GROQ_STT_MODEL"]);
        let c = parse_config(&format!(
            "{base}STT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g/v1\nGROQ_API_KEY=k2\nGROQ_STT_MODEL=w\nTTS_PROVIDER=openrouter\nOPENROUTER_TTS_MODEL=openai/gpt-audio-mini\n"
        ))
        .unwrap();
        assert_eq!(c.tts.map(|e| e.model), Some("openai/gpt-audio-mini".into()));
        assert_eq!(c.voice, "alloy");
        assert_eq!(c.tavily_url, "https://api.tavily.com");
        // the phone sends web search through the Sorarin server; a later line wins (the session key appended)
        let c = parse_config(&format!(
            "{base}STT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g/v1\nGROQ_API_KEY=k2\nGROQ_STT_MODEL=w\nTAVILY_BASE_URL=https://s/v1/tavily/\nTAVILY_API_KEY=session\n"
        ))
        .unwrap();
        assert_eq!((c.tavily_url.as_str(), c.tavily.as_str()), ("https://s/v1/tavily", "session"));
        assert_eq!(c.lokasi.as_deref(), Some("Sukamaju"));
        // the town is optional: the phone takes it from the user's position
        let c = parse_config(&format!("{}STT_PROVIDER=GROQ
GROQ_BASE_URL=https://g/v1
GROQ_API_KEY=k2
GROQ_STT_MODEL=w
", base.replace("LOKASI=Sukamaju
", ""))).unwrap();
        assert_eq!(c.lokasi, None);
    }
}
