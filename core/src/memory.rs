//! What Sora remembers about the owner (`ingat`) and how the owner wants her to behave (the custom instructions in
//! `Tentang kamu` and `Cara Sora menjawab`, and the "Sora boleh mengingat" switch). Facts live in `/memories`;
//! the instructions and the switch in the account's `/settings`, read together from `/prefs` so the glasses (a
//! device token, not a phone session) get them too.
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Value};

/// The tool that saves, rewrites and forgets facts.
pub const TOOL: &str = "ingat";

/// One remembered fact, kept from the talk that said it.
#[derive(Clone, Debug, PartialEq)]
pub struct Fact {
    pub id: String,
    pub text: String,
    pub created: u64,
}

/// What the prompt uses for this conversation.
#[derive(Clone, Debug, PartialEq)]
pub struct Context {
    pub about: String,
    pub style: String,
    /// The owner's switch; on unless turned off.
    pub remember: bool,
    pub facts: Vec<Fact>,
}

impl Default for Context {
    fn default() -> Self {
        Self { about: String::new(), style: String::new(), remember: true, facts: vec![] }
    }
}

/// The facts endpoint, when this device talks to the Sorarin server (like [`crate::memos::memos_url`]).
pub fn memories_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/memories", crate::pairing::SERVER))
}

/// The endpoint that returns the instructions, the switch and the facts in one call.
fn prefs_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/prefs", crate::pairing::SERVER))
}

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    json!({"type": "function", "function": {"name": TOOL,
        "description": "What Sora remembers about the owner, on every device and after the talk is gone: their name \
            and how they are called, preferences, people close to them, and recurring context. Save a fact \
            automatically when the owner says something worth keeping in another talk; do not wait to be asked. \
            Never save secrets or credentials (passwords, PINs, card numbers, ⟦rahasia-N⟧ placeholders). add makes \
            a new fact from `text`; update rewrites one by `id`; forget removes one by `id`. The ids are in the \
            system prompt's list of remembered facts.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "update", "forget"]},
            "id": s("update/forget: the fact's id, from the list in the system prompt."),
            "text": s("add/update: one short fact in the owner's words (at most 300 characters).")
        }, "required": ["action"]}}})
}

fn facts(text: &Value) -> Vec<Fact> {
    text.as_object().into_iter().flatten().filter_map(|(id, f)| {
        Some(Fact { id: id.clone(), text: f["text"].as_str()?.to_string(), created: f["created"].as_u64()? })
    }).collect()
}

/// Each custom-instructions field, in characters: the app's limit, kept here too since `/settings` takes any text.
pub const MAX_INSTRUCTION: usize = 1500;

fn instruction(v: &Value) -> String {
    v.as_str().unwrap_or("").trim().chars().take(MAX_INSTRUCTION).collect()
}

/// The owner's instructions, switch and facts; None when the account can't be read (offline, own keys).
pub fn context(cfg: &Config, http: &dyn Http) -> Option<Context> {
    let url = prefs_url(cfg)?;
    let m = crate::finance::call(http, &url, &cfg.llm.key, "GET", None).ok()?;
    // a Map panics on a missing key: an older server or an empty /prefs must not crash the turn
    let at = |k: &str| m.get(k).unwrap_or(&Value::Null);
    Some(Context {
        about: instruction(at("about")),
        style: instruction(at("style")),
        remember: at("remember").as_bool().unwrap_or(true),
        facts: facts(at("facts")),
    })
}

/// The remembered facts for the prompt: newest first, at most [`MAX_FACTS`] and [`MAX_CHARS`] characters, with their
/// ids so the model can update or forget one. None when nothing is worth a line.
pub fn prompt_list(facts: &[Fact]) -> Option<String> {
    let mut newest = facts.to_vec();
    newest.sort_by(|a, b| b.created.cmp(&a.created));
    let mut out = String::new();
    for f in newest.iter().take(MAX_FACTS) {
        let line = format!("- [{}] {}\n", f.id, f.text.trim());
        if out.len() + line.len() > MAX_CHARS {
            break;
        }
        out.push_str(&line);
    }
    (!out.is_empty()).then_some(out)
}

/// How many facts a prompt carries, and how many characters of them.
pub const MAX_FACTS: usize = 100;
pub const MAX_CHARS: usize = 2000;

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    let url = memories_url(cfg).ok_or("memory works only when signed in to Sora")?;
    let key = &cfg.llm.key;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let now = host.now().map_or(0, |(t, _, _)| t.max(0) as u64);
    let all = crate::finance::call(http, &url, key, "GET", None)?;
    let action = arg("action");
    let text = arg("text");
    if matches!(action.as_str(), "add" | "update") {
        if text.is_empty() {
            return Err(format!("{action} needs `text`"));
        }
        if text.chars().count() > 300 {
            return Err("that fact is too long; keep it under 300 characters".into());
        }
        if text.contains("⟦rahasia") {
            return Err("never save a secret or a ⟦rahasia-N⟧ placeholder as a fact".into());
        }
    }
    let (id, fact) = match action.as_str() {
        "add" => {
            let tag: u32 = text.bytes().fold(0u32, |h, b| h.wrapping_mul(31).wrapping_add(b as u32)) % 10_000;
            let id = format!("f{now}_{tag}");
            (id, json!({"text": text, "created": now}))
        }
        "update" => {
            let id = arg("id");
            let old = all.get(&id).ok_or("no fact with that id; the ids are in the system prompt's list")?;
            (id, json!({"text": text, "created": old["created"].as_u64().unwrap_or(now)}))
        }
        "forget" => {
            let id = arg("id");
            if !all.contains_key(&id) {
                return Err("no fact with that id; the ids are in the system prompt's list".into());
            }
            let mut forget = serde_json::Map::new();
            forget.insert(id.clone(), Value::Null);
            crate::finance::call(http, &url, key, "PUT", Some(&Value::Object(forget)))?;
            return Ok(json!({"forgotten": id}).to_string());
        }
        other => return Err(format!("unknown action \"{other}\"")),
    };
    let mut update = serde_json::Map::new();
    update.insert(id.clone(), fact);
    crate::finance::call(http, &url, key, "PUT", Some(&Value::Object(update)))?;
    Ok(json!({"saved": id}).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::FakeHost;
    use std::sync::Mutex;

    fn server() -> Config {
        let mut c = crate::tools::tests::own_keys();
        c.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        c
    }

    /// `/prefs` and `/memories` as the Sorarin server keeps them; a PUT merges per id, null forgets.
    #[derive(Default)]
    struct Server(Mutex<Value>);

    impl Http for Server {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert!(headers.contains(&("Authorization", "Bearer k")));
            let mut all = self.0.lock().unwrap();
            if url.ends_with("/prefs") {
                return Ok((200, all["prefs"].to_string().into_bytes()));
            }
            assert_eq!(url, format!("{}/memories", crate::pairing::SERVER));
            let facts = &mut all["facts"];
            if method == "PUT" {
                let Value::Object(update) = serde_json::from_slice(body).unwrap() else { panic!() };
                let map = facts.as_object_mut().unwrap();
                for (k, v) in update {
                    if v.is_null() {
                        map.remove(&k);
                    } else {
                        map.insert(k, v);
                    }
                }
            }
            Ok((200, facts.to_string().into_bytes()))
        }

        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn context_reads_instructions_switch_and_facts() {
        let s = Server(Mutex::new(json!({
            "prefs": {"about": "Aku Donny.", "style": "Singkat.", "remember": false,
                      "facts": {"f1": {"text": "suka kopi", "created": 2}}},
            "facts": {}
        })));
        let c = context(&server(), &s).unwrap();
        assert_eq!((c.about.as_str(), c.style.as_str(), c.remember), ("Aku Donny.", "Singkat.", false));
        assert_eq!(c.facts, [Fact { id: "f1".into(), text: "suka kopi".into(), created: 2 }]);
        // defaults: remembering is on, no instructions, no facts
        let s = Server(Mutex::new(json!({"prefs": {}, "facts": {}})));
        let c = context(&server(), &s).unwrap();
        assert_eq!(c, Context { about: String::new(), style: String::new(), remember: true, facts: vec![] });
        // a field longer than the app allows is cut, not sent whole in every prompt
        let s = Server(Mutex::new(json!({"prefs": {"about": "a".repeat(5000)}, "facts": {}})));
        assert_eq!(context(&server(), &s).unwrap().about.chars().count(), MAX_INSTRUCTION);
        // own keys: no server, no context
        assert_eq!(context(&crate::tools::tests::own_keys(), &s), None);
    }

    #[test]
    fn the_prompt_list_keeps_the_newest_and_stops_at_the_cap() {
        let facts: Vec<Fact> = (0..150).map(|i| Fact { id: format!("f{i}"), text: "x".repeat(10), created: i }).collect();
        let list = prompt_list(&facts).unwrap();
        assert_eq!(list.lines().count(), MAX_FACTS);
        assert!(list.contains("[f149]"), "newest first");
        assert!(!list.contains("[f0]"), "the oldest fall off the end");
        assert!(list.len() <= MAX_CHARS);
        assert_eq!(prompt_list(&[]), None);
    }

    #[test]
    fn ingat_adds_updates_and_forgets_one_fact() {
        let s = Server(Mutex::new(json!({"prefs": {}, "facts": {}})));
        let h = FakeHost::default();
        let cfg = server();
        let added: Value = serde_json::from_str(&run(&cfg, &s, &h, &json!({"action": "add", "text": "namanya Donny"})).unwrap()).unwrap();
        let id = added["saved"].as_str().unwrap().to_string();
        assert_eq!(s.0.lock().unwrap()["facts"][&id]["text"], "namanya Donny");
        run(&cfg, &s, &h, &json!({"action": "update", "id": id, "text": "namanya Donny, dipanggil Don"})).unwrap();
        assert_eq!(s.0.lock().unwrap()["facts"][&id]["text"], "namanya Donny, dipanggil Don");
        run(&cfg, &s, &h, &json!({"action": "forget", "id": id})).unwrap();
        assert_eq!(s.0.lock().unwrap()["facts"], json!({}));
        assert!(run(&cfg, &s, &h, &json!({"action": "forget", "id": "nope"})).is_err());
        assert!(run(&cfg, &s, &h, &json!({"action": "add", "text": "   "})).is_err());
        assert!(run(&cfg, &s, &h, &json!({"action": "add", "text": "x".repeat(301)})).is_err());
        assert!(run(&cfg, &s, &h, &json!({"action": "add", "text": "sandi ⟦rahasia-1⟧"})).is_err());
        assert!(run(&crate::tools::tests::own_keys(), &s, &h, &json!({"action": "add", "text": "x"})).is_err(), "signed in only");
    }
}