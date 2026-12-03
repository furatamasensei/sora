//! Past talks with Sora (`sesi_lama`): every talk is saved to the Sorarin server (`/sessions`, sealed there) after each
//! turn, so any device can open an earlier one when the user asks ("tadi kamu bilang apa?").
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Map, Value};

pub const TOOL: &str = "sesi_lama";
const KEEP: usize = 50;
const NONE: &str = "Belum ada sesi sebelumnya.";

/// Only when signed in to the Sorarin server, like `keuangan`.
pub fn sessions_url(cfg: &Config) -> Option<String> {
    crate::finance::finance_url(cfg).map(|_| format!("{}/sessions", crate::pairing::SERVER))
}

pub fn spec() -> Value {
    json!({"type": "function", "function": {"name": TOOL,
        "description": "Earlier talks with the user (each wake starts a new one), from any of their devices. Use when the \
            user asks about something said before this talk (\"tadi kamu bilang apa?\", \"what did you say last time?\"). \
            Without arguments reads the last earlier talk; index 1 the one before it, and so on; list: true lists recent ones. \
            Answer from it in your own words, as a short natural recap of what the talk was about and how it ended (e.g. \
            \"Tadi kita ngecek agendamu hari ini, ternyata kosong.\"): never retell it turn by turn (\"kamu nanya…, aku \
            jawab…\") and never copy its wording.",
        "parameters": {"type": "object", "properties": {
            "index": {"type": "integer", "description": "0 = the last earlier talk (default), 1 = the one before, …"},
            "list": {"type": "boolean", "description": "true: list recent talks (time, device, first line) instead."}
        }}}})
}

/// The user's words and Sora's final replies: no tool calls or results, no photos.
pub fn turns(history: &[Value]) -> Vec<Value> {
    history
        .iter()
        .filter_map(|m| {
            let text = m["content"].as_str().map(str::trim).filter(|t| !t.is_empty())?;
            let text = &unplaced(text);
            match m["role"].as_str()? {
                "user" => Some(json!({"role": "user", "text": text})),
                "assistant" if m.get("tool_calls").is_none_or(|c| c.as_array().is_none_or(Vec::is_empty)) => Some(json!({"role": "assistant", "text": text})),
                _ => None,
            }
        })
        .collect()
}

/// `⟦rahasia-N⟧` → `[rahasia]`: a placeholder only means something in its own talk's vault.
fn unplaced(text: &str) -> String {
    let mut out = String::new();
    let mut rest = text;
    while let Some(i) = rest.find("⟦rahasia-") {
        let Some(j) = rest[i..].find('⟧') else { break };
        out.push_str(&rest[..i]);
        out.push_str("[rahasia]");
        rest = &rest[i + j + '⟧'.len_utf8()..];
    }
    out.push_str(rest);
    out
}

fn started(s: &Value) -> u64 {
    s["started"].as_u64().unwrap_or(0)
}

/// Last activity (sessions saved before it was kept: their start).
pub fn updated(s: &Value) -> u64 {
    s["updated"].as_u64().unwrap_or_else(|| started(s))
}

/// The ids past the `KEEP` most recently active (counting `keep`, which always stays): a reopened old talk is not
/// dropped while it is in use. An archived talk counts by its last activity like any other: archiving neither
/// protects it nor drops it earlier.
pub fn stale(all: &Map<String, Value>, keep: &str) -> Vec<String> {
    let mut others: Vec<(&String, u64)> = all.iter().filter(|(k, _)| *k != keep).map(|(k, v)| (k, updated(v))).collect();
    others.sort_by(|a, b| b.1.cmp(&a.1));
    others.into_iter().skip(KEEP - 1).map(|(k, _)| k.clone()).collect()
}

/// A stored conversation: when it started and was last active (Unix seconds), and its turns (`{role, text}`).
pub struct Stored {
    pub started: u64,
    pub updated: u64,
    pub turns: Vec<Value>,
    /// Written by the model after the first answer (`make_title`); None before that.
    pub title: Option<String>,
}

/// The stored conversation `id`.
pub fn load(cfg: &Config, http: &dyn Http, id: &str) -> Result<Stored, String> {
    let url = sessions_url(cfg).ok_or("percakapan tersimpan hanya ada saat masuk ke akun Sora")?;
    let all = crate::finance::call(http, &url, &cfg.llm.key, "GET", None)?;
    let s = all.get(id).ok_or("percakapan itu sudah tidak ada")?;
    Ok(Stored {
        started: started(s),
        updated: updated(s),
        turns: s["turns"].as_array().cloned().unwrap_or_default(),
        title: s["title"].as_str().map(str::to_string),
    })
}

/// Saves the talk `id` (upsert) as active at `now`; the first save of a talk also drops the least recently active
/// beyond `KEEP`. A talk archived in the app stays archived: the server keeps the flag when this save leaves it out.
#[allow(clippy::too_many_arguments)]
pub fn save(cfg: &Config, http: &dyn Http, host: &dyn Host, id: &str, started: u64, now: u64, first: bool, title: Option<&str>, history: &[Value]) -> Result<(), String> {
    let Some(url) = sessions_url(cfg) else { return Ok(()) };
    let key = &cfg.llm.key;
    let mut update = Map::new();
    if first {
        for old in stale(&crate::finance::call(http, &url, key, "GET", None)?, id) {
            update.insert(old, Value::Null);
        }
    }
    let mut talk = json!({"started": started, "updated": now, "device": host.device(), "turns": turns(history)});
    if let Some(t) = title {
        talk["title"] = json!(t);
    }
    update.insert(id.into(), talk);
    crate::finance::call(http, &url, key, "PUT", Some(&Value::Object(update))).map(|_| ())
}

/// A short title for a conversation from its first question and answer (as saved: note secrets scrubbed), by the
/// conversation's own model. Measured 2026-11-30 with claude-haiku-5.5: 202 + 18 tokens, $0.0000292 a title.
pub fn make_title(cfg: &Config, http: &dyn Http, history: &[Value]) -> Result<String, String> {
    let t = turns(history);
    let said = |role: &str| t.iter().find(|x| x["role"] == role).and_then(|x| x["text"].as_str()).map(|s| s.chars().take(600).collect::<String>());
    let (Some(q), Some(a)) = (said("user"), said("assistant")) else { return Err("belum ada tanya-jawab".into()) };
    let body = json!({
        "model": cfg.llm.model,
        "max_tokens": 24,
        "temperature": 0.3,
        "messages": [
            {"role": "system", "content": "Beri judul percakapan ini: 2-5 kata bahasa Indonesia, tanpa tanda kutip, tanpa titik. Balas judulnya saja."},
            {"role": "user", "content": format!("Pengguna: {q}\nSora: {}", crate::text::without_ui(&a))},
        ],
    });
    let v = crate::net::post_json(http, &format!("{}/chat/completions", cfg.llm.url), &cfg.llm.key, &[], &body)?;
    clean_title(v["choices"][0]["message"]["content"].as_str().unwrap_or("")).ok_or_else(|| "judul kosong".into())
}

/// The model's title as shown: one line, no quotes or closing period, at most 60 characters.
fn clean_title(s: &str) -> Option<String> {
    let line = s.lines().find(|l| !l.trim().is_empty())?.trim();
    let t = line.trim_matches(|c: char| matches!(c, '"' | '\'' | '“' | '”' | '*' | '#') || c.is_whitespace()).trim_end_matches('.').trim();
    (!t.is_empty()).then(|| t.chars().take(60).collect())
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value, current: &str) -> Result<String, String> {
    let url = sessions_url(cfg).ok_or("sessions work only when signed in to Sora")?;
    let all = crate::finance::call(http, &url, &cfg.llm.key, "GET", None)?;
    Ok(answer(&all, args, current, host.now().map_or(0, |(_, o, _)| o)))
}

/// The reply to `sesi_lama` from every saved talk, newest first, never the `current` one.
fn answer(all: &Map<String, Value>, args: &Value, current: &str, offset: i32) -> String {
    let mut past: Vec<&Value> = all.iter().filter(|(k, _)| *k != current).map(|(_, v)| v).collect();
    past.sort_by_key(|s| std::cmp::Reverse(started(s)));
    let when = |s: &Value| crate::time::format(started(s) as i64, offset, "", "%A, %d %B %Y %H.%M");
    if args["list"].as_bool() == Some(true) {
        let lines: Vec<Value> = past
            .iter()
            .take(10)
            .enumerate()
            .map(|(i, s)| {
                let first = s["turns"].as_array().and_then(|t| t.iter().find(|t| t["role"] == "user")).and_then(|t| t["text"].as_str()).unwrap_or("");
                json!({"index": i, "waktu": when(s), "perangkat": s["device"], "awal": first.chars().take(120).collect::<String>()})
            })
            .collect();
        return if lines.is_empty() { NONE.into() } else { Value::Array(lines).to_string() };
    }
    let i = args["index"].as_u64().unwrap_or(0) as usize;
    match past.get(i) {
        Some(s) => json!({"waktu": when(s), "perangkat": s["device"], "giliran": s["turns"]}).to_string(),
        None => NONE.into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::{own_keys, FakeHost};
    use std::sync::Mutex;

    /// The server's `/sessions`: an object merged per id, `null` deletes, an archived flag kept.
    #[derive(Default)]
    struct Srv(Mutex<Map<String, Value>>);

    impl Http for Srv {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert_eq!(url, format!("{}/sessions", crate::pairing::SERVER));
            assert!(headers.contains(&("Authorization", "Bearer k")));
            let mut m = self.0.lock().unwrap();
            if method == "PUT" {
                let Value::Object(u) = serde_json::from_slice(body).unwrap() else { panic!() };
                for (k, mut v) in u {
                    if v.is_null() {
                        m.remove(&k);
                    } else {
                        // the server keeps an archived flag a save leaves out (sorarin accounts::keep_archived)
                        if v.get("archived").is_none() && m.get(&k).is_some_and(|o| o["archived"] == true) {
                            v["archived"] = json!(true);
                        }
                        m.insert(k, v);
                    }
                }
            }
            Ok((200, Value::Object(m.clone()).to_string().into_bytes()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    fn signed_in() -> Config {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        cfg
    }

    #[test]
    fn turns_keep_only_words_and_final_replies() {
        let h = [
            json!({"role": "user", "content": "hai"}),
            json!({"role": "assistant", "content": "cek dulu", "tool_calls": [{"id": "1"}]}),
            json!({"role": "tool", "tool_call_id": "1", "content": "{}"}),
            json!({"role": "assistant", "content": "Halo!"}),
            json!({"role": "user", "content": [{"type": "text", "text": "foto:"}]}),
        ];
        assert_eq!(turns(&h), [json!({"role": "user", "text": "hai"}), json!({"role": "assistant", "text": "Halo!"})]);
    }

    /// A placeholder points into one talk's vault; in a later talk it would unlock a different secret.
    #[test]
    fn saved_turns_drop_secret_placeholders() {
        let h = [json!({"role": "assistant", "content": "Sandinya ⟦rahasia-1⟧, PIN ⟦rahasia-12⟧."})];
        assert_eq!(turns(&h)[0]["text"], "Sandinya [rahasia], PIN [rahasia].");
    }

    #[test]
    fn a_title_is_one_clean_line() {
        assert_eq!(clean_title("\"Mencari Warung Bakso.\"

lainnya").as_deref(), Some("Mencari Warung Bakso"));
        assert_eq!(clean_title("**Judul**").as_deref(), Some("Judul"));
        assert_eq!(clean_title("  
 "), None);
        assert_eq!(clean_title(&"a".repeat(90)).map(|t| t.chars().count()), Some(60));
    }

    #[test]
    fn stale_keeps_newest_fifty() {
        let mut all = Map::new();
        for i in 1..=52u64 {
            all.insert(format!("s{i}"), json!({"started": i, "device": "HP", "turns": []}));
        }
        let mut s = stale(&all, "s1");
        s.sort();
        assert_eq!(s, ["s2", "s3"], "50 kept: the newest 49 plus the current one");
    }

    #[test]
    fn continuing_an_archived_talk_keeps_it_archived() {
        let cfg = signed_in();
        let srv = Srv::default();
        srv.0.lock().unwrap().insert(
            "a".into(),
            json!({"started": 1, "updated": 2, "device": "HP", "turns": [{"role": "user", "text": "kemarin"}], "archived": true}),
        );
        save(&cfg, &srv, &FakeHost::default(), "a", 1, 9, false, Some("Kemarin"), &[json!({"role": "user", "content": "lanjut"})]).unwrap();
        let a = srv.0.lock().unwrap().get("a").cloned().unwrap();
        assert_eq!(a["archived"], true, "still archived");
        assert_eq!(a["updated"], 9);
        assert_eq!(a["title"], "Kemarin");
        assert_eq!(a["turns"][0]["text"], "lanjut");
    }

    #[test]
    fn sesi_lama_reads_archived_talks() {
        let mut all = Map::new();
        all.insert(
            "old".into(),
            json!({"started": 5, "device": "HP", "turns": [{"role": "user", "text": "kemarin"}], "archived": true}),
        );
        let out = answer(&all, &json!({}), "now", 0);
        assert!(out.contains("kemarin"), "{out}");
    }

    #[test]
    fn archived_talks_are_pruned_by_activity_like_others() {
        let mut all = Map::new();
        for i in 1..=52u64 {
            let mut s = json!({"started": i, "device": "HP", "turns": []});
            if i == 1 {
                s["archived"] = json!(true);
            }
            all.insert(format!("s{i}"), s);
        }
        let mut s = stale(&all, "s52");
        s.sort();
        assert_eq!(s, ["s1", "s2"], "the oldest goes first, archived or not; no extra drop");
    }

    #[test]
    fn stale_counts_last_activity_not_the_start() {
        let mut all = Map::new();
        for i in 1..=52u64 {
            all.insert(format!("s{i}"), json!({"started": i, "device": "HP", "turns": []}));
        }
        // the oldest talk, reopened and continued just now
        all.insert("s2".into(), json!({"started": 2, "updated": 1000, "device": "HP", "turns": []}));
        let mut s = stale(&all, "s52");
        s.sort();
        assert_eq!(s, ["s1", "s3"], "s2 was active last: it stays");
    }

    #[test]
    fn past_skips_current() {
        let mut all = Map::new();
        all.insert("now".into(), json!({"started": 9, "device": "HP", "turns": [{"role": "user", "text": "sekarang"}]}));
        assert_eq!(answer(&all, &json!({}), "now", 0), NONE);
        all.insert("old".into(), json!({"started": 5, "device": "laptop", "turns": [{"role": "user", "text": "kemarin"}]}));
        let out = answer(&all, &json!({}), "now", 0);
        assert!(out.contains("kemarin") && !out.contains("sekarang"), "{out}");
        let list = answer(&all, &json!({"list": true}), "now", 0);
        assert!(list.contains("laptop") && list.contains("kemarin"), "{list}");
    }
}
