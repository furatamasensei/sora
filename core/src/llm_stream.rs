//! A streamed chat completion (server-sent events, OpenAI style) put back together into the one message the
//! non-streamed API returns, so the agent's tool loop stays the same while the reply's text can be shown as it
//! is written.
use serde_json::{json, Map, Value};

#[derive(Default)]
pub struct Assembler {
    content: String,
    reasoning: String,
    /// Tool calls by their `index`: id, name, arguments so far.
    calls: Vec<(String, String, String)>,
    /// The whole body when the provider answered without SSE (a plain JSON message).
    plain: String,
    usage: Option<Value>,
}

impl Assembler {
    /// One line of the response. Returns the reply's text so far when this line added to it and no tool call
    /// has started (a tool round's text is a short "let me check", not the answer).
    pub fn push(&mut self, line: &str) -> Option<&str> {
        let line = line.trim();
        let Some(data) = line.strip_prefix("data:") else {
            // SSE comments (": OPENROUTER PROCESSING" keep-alives) and other fields are not the answer; only a JSON
            // body (a provider that did not stream, or an error) is
            if !line.is_empty() && (!self.plain.is_empty() || line.starts_with('{')) {
                self.plain.push_str(line);
                if let Ok(v) = serde_json::from_str::<Value>(&self.plain) {
                    self.usage = v.get("usage").cloned().or(self.usage.take());
                }
            }
            return None;
        };
        let Ok(v) = serde_json::from_str::<Value>(data.trim()) else { return None }; // "[DONE]"
        if v["usage"].is_object() {
            self.usage = Some(v["usage"].clone());
        }
        let d = &v["choices"][0]["delta"];
        if let Some(r) = d["reasoning_content"].as_str() {
            self.reasoning.push_str(r);
        }
        for c in d["tool_calls"].as_array().into_iter().flatten() {
            let i = c["index"].as_u64().unwrap_or(self.calls.len() as u64) as usize;
            while self.calls.len() <= i {
                self.calls.push(Default::default());
            }
            let call = &mut self.calls[i];
            if let Some(id) = c["id"].as_str() {
                call.0 = id.into();
            }
            call.1.push_str(c["function"]["name"].as_str().unwrap_or(""));
            call.2.push_str(c["function"]["arguments"].as_str().unwrap_or(""));
        }
        let text = d["content"].as_str().filter(|t| !t.is_empty())?;
        self.content.push_str(text);
        self.calls.is_empty().then_some(self.content.as_str())
    }

    /// Provider-reported usage (`usage.cost` etc.), when sent.
    pub fn usage(&self) -> Option<&Value> {
        self.usage.as_ref()
    }

    /// The assembled assistant message, shaped like `choices[0].message` of a non-streamed answer.
    pub fn finish(mut self) -> Result<Value, String> {
        if !self.plain.is_empty() {
            let v: Value = serde_json::from_str(&self.plain).map_err(|_| format!("respons LLM aneh: {}", self.plain))?;
            if let Some(e) = v.get("error") {
                return Err(format!("LLM menolak: {}", e["message"].as_str().map_or_else(|| e.to_string(), str::to_string)));
            }
            self.usage = v.get("usage").cloned().or(self.usage);
            return v["choices"][0]["message"].as_object().map(|m| Value::Object(m.clone())).ok_or_else(|| format!("respons LLM aneh: {v}"));
        }
        if self.content.is_empty() && self.calls.is_empty() && self.reasoning.is_empty() {
            return Err("LLM tidak mengirim jawaban".into());
        }
        let mut m = Map::new();
        m.insert("role".into(), json!("assistant"));
        m.insert("content".into(), json!(self.content));
        if !self.reasoning.is_empty() {
            m.insert("reasoning_content".into(), json!(self.reasoning));
        }
        if !self.calls.is_empty() {
            let calls: Vec<Value> = self
                .calls
                .into_iter()
                .map(|(id, name, args)| json!({"id": id, "type": "function", "function": {"name": name, "arguments": args}}))
                .collect();
            m.insert("tool_calls".into(), json!(calls));
        }
        Ok(Value::Object(m))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feed(lines: &[&str]) -> (Vec<String>, Value) {
        let mut a = Assembler::default();
        let mut parts = vec![];
        for l in lines {
            if let Some(t) = a.push(l) {
                parts.push(t.to_string());
            }
        }
        (parts, a.finish().unwrap())
    }

    #[test]
    fn content_deltas_become_one_reply_and_each_step_is_the_text_so_far() {
        let (parts, m) = feed(&[
            r#"data: {"choices":[{"delta":{"role":"assistant","content":"Hai"}}]}"#,
            "",
            r#"data: {"choices":[{"delta":{"content":", apa"}}]}"#,
            r#"data: {"choices":[{"delta":{"content":" kabar?"}}],"usage":{"cost":0.0004}}"#,
            "data: [DONE]",
        ]);
        assert_eq!(parts, ["Hai", "Hai, apa", "Hai, apa kabar?"]);
        assert_eq!(m["role"], "assistant");
        assert_eq!(m["content"], "Hai, apa kabar?");
        assert!(m.get("tool_calls").is_none());
    }

    #[test]
    fn tool_calls_split_across_lines_are_put_back_together_and_stop_the_parts() {
        let (parts, m) = feed(&[
            r#"data: {"choices":[{"delta":{"content":"Sebentar, "}}]}"#,
            r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","type":"function","function":{"name":"cari_web","arguments":""}}]}}]}"#,
            r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"q\":"}}]}}]}"#,
            r#"data: {"choices":[{"delta":{"tool_calls":[{"index":1,"id":"c2","function":{"name":"waktu","arguments":"{}"}}]}}]}"#,
            r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"kurs\"}"}}],"content":"aku cek"}}]}"#,
            "data: [DONE]",
        ]);
        assert_eq!(parts, ["Sebentar, "], "no parts once a tool call started");
        let calls = m["tool_calls"].as_array().unwrap();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0]["id"], "c1");
        assert_eq!(calls[0]["type"], "function");
        assert_eq!(calls[0]["function"]["name"], "cari_web");
        assert_eq!(calls[0]["function"]["arguments"], r#"{"q":"kurs"}"#);
        assert_eq!(calls[1]["function"]["name"], "waktu");
        assert_eq!(m["content"], "Sebentar, aku cek");
    }

    /// Seen on the phone: OpenRouter sends ": OPENROUTER PROCESSING" keep-alives between the deltas.
    #[test]
    fn sse_comments_and_other_fields_are_skipped() {
        let (parts, m) = feed(&[
            ": OPENROUTER PROCESSING",
            r#"data: {"choices":[{"delta":{"content":"Pelangi"}}]}"#,
            ": OPENROUTER PROCESSING",
            "event: message",
            "id: 7",
            r#"data: {"choices":[{"delta":{"content":" indah"}}]}"#,
            "data: [DONE]",
        ]);
        assert_eq!(parts, ["Pelangi", "Pelangi indah"]);
        assert_eq!(m["content"], "Pelangi indah");
    }

    #[test]
    fn reasoning_and_usage_are_kept() {
        let mut a = Assembler::default();
        a.push(r#"data: {"choices":[{"delta":{"reasoning_content":"hmm"}}]}"#);
        a.push(r#"data: {"choices":[{"delta":{"content":"ok"}}]}"#);
        a.push(r#"data: {"choices":[],"usage":{"cost":0.001}}"#);
        assert_eq!(a.usage().unwrap()["cost"], 0.001);
        let m = a.finish().unwrap();
        assert_eq!(m["reasoning_content"], "hmm", "DeepSeek wants it echoed back");
    }

    #[test]
    fn a_plain_json_answer_still_works() {
        let mut a = Assembler::default();
        assert!(a.push(r#"{"choices":[{"message":{"role":"assistant","content":"halo"}}],"usage":{"cost":0.002}}"#).is_none());
        assert_eq!(a.usage().unwrap()["cost"], 0.002);
        assert_eq!(a.finish().unwrap()["content"], "halo");
    }

    #[test]
    fn an_error_body_is_an_error() {
        let mut a = Assembler::default();
        a.push(r#"{"error":{"message":"rate limited"}}"#);
        assert!(a.finish().unwrap_err().contains("rate limited"));
        assert!(Assembler::default().finish().is_err(), "nothing came back");
    }
}
