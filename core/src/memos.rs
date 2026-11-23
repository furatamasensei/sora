//! The user's free-text notes (`catatan`): a title and a body of any length, kept on the Sorarin server
//! (`/memos`, sealed there) so the phone, computers and glasses share them. To-do items with check boxes are the
//! separate `daftar` ([`crate::lists`]).
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Map, Value};

/// The notes endpoint, when this device talks to the Sorarin server (like [`crate::lists::notes_url`]).
pub fn memos_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/memos", crate::pairing::SERVER))
}

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    json!({"type": "function", "function": {"name": "catatan",
        "description": "The user's notes: free text of any length with an optional title (ideas, meeting notes, \
            things to remember), on all their devices. Not for to-do items with check boxes (that is `daftar`). \
            list shows them newest first, pinned on top; search finds words in titles and bodies; show reads one \
            in full; append adds a line to one; update replaces its title and/or body.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "list", "search", "show", "append", "update", "pin", "unpin", "delete"]},
            "id": s("show/append/update/pin/unpin/delete: the note's id from list or search, or its exact title."),
            "title": s("add/update: optional title, in the user's words."),
            "body": s("add/update: the text. append: the line to add."),
            "query": s("search: words to look for.")
        }, "required": ["action"]}}})
}

fn call(http: &dyn Http, url: &str, key: &str, method: &str, body: Option<&Value>) -> Result<Map<String, Value>, String> {
    let auth = format!("Bearer {key}");
    let h = [("Authorization", auth.as_str()), ("User-Agent", crate::net::UA), ("Content-Type", "application/json")];
    let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
    match crate::net::json_reply(url, http.send(method, url, &h, &body))? {
        Value::Object(m) => Ok(m),
        _ => Err("notes: unexpected reply".into()),
    }
}

fn text(m: &Value, k: &str) -> String {
    m[k].as_str().unwrap_or("").to_string()
}

/// A line for list/search: id, title, the start of the body, pinned, updated.
fn brief(id: &str, m: &Value) -> Value {
    let body = text(m, "body");
    let preview: String = body.lines().next().unwrap_or("").chars().take(80).collect();
    let mut o = json!({"id": id, "title": text(m, "title"), "preview": preview});
    if m["pinned"] == json!(true) {
        o["pinned"] = json!(true);
    }
    o
}

/// Pinned first, then newest first.
fn ordered(all: &Map<String, Value>) -> Vec<(&String, &Value)> {
    let mut v: Vec<_> = all.iter().collect();
    v.sort_by_key(|(_, m)| (m["pinned"] != json!(true), std::cmp::Reverse(m["updated"].as_u64().unwrap_or(0))));
    v
}

/// The id `which` names: an id, else a title (case-insensitive).
fn resolve<'a>(all: &'a Map<String, Value>, which: &str) -> Result<&'a String, String> {
    let w = which.trim();
    all.get_key_value(w)
        .map(|(k, _)| k)
        .or_else(|| all.iter().find(|(_, m)| text(m, "title").trim().eq_ignore_ascii_case(w)).map(|(k, _)| k))
        .ok_or_else(|| format!("no note \"{w}\"; use list or search for its id"))
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    // shortcut: notes need the server (no offline copy like `daftar`), add one if glasses go offline a lot
    let url = memos_url(cfg).ok_or("notes work only when signed in to Sora (not with own API keys)")?;
    let key = &cfg.llm.key;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let now = host.now().map_or(0, |(t, _, _)| t.max(0) as u64);
    let put = |id: &str, memo: Value| call(http, &url, key, "PUT", Some(&json!({ id: memo })));
    let action = arg("action");
    if action == "add" {
        let body = arg("body");
        if body.is_empty() {
            return Err("add needs `body`".into());
        }
        // unique enough across devices: the time plus a few characters of the text
        let tag: u32 = body.bytes().fold(0u32, |h, b| h.wrapping_mul(31).wrapping_add(b as u32)) % 10_000;
        let id = format!("n{now}_{tag}");
        let mut memo = json!({"body": body, "updated": now});
        if !arg("title").is_empty() {
            memo["title"] = json!(arg("title"));
        }
        put(&id, memo)?;
        return Ok(json!({"added": id, "title": arg("title")}).to_string());
    }
    // folders (`folder: true`) organise notes in the app; Sora sees only the notes
    let all: Map<String, Value> = call(http, &url, key, "GET", None)?.into_iter().filter(|(_, m)| m["folder"] != json!(true)).collect();
    match action.as_str() {
        "list" => Ok(json!({"notes": ordered(&all).into_iter().map(|(k, m)| brief(k, m)).collect::<Vec<_>>()}).to_string()),
        "search" => {
            let q = arg("query").to_lowercase();
            if q.is_empty() {
                return Err("search needs `query`".into());
            }
            let words: Vec<&str> = q.split_whitespace().collect();
            let hits: Vec<Value> = ordered(&all)
                .into_iter()
                .filter(|(_, m)| {
                    let hay = format!("{} {}", text(m, "title"), text(m, "body")).to_lowercase();
                    words.iter().all(|w| hay.contains(w))
                })
                .map(|(k, m)| brief(k, m))
                .collect();
            Ok(json!({"query": arg("query"), "notes": hits}).to_string())
        }
        "show" => {
            let id = resolve(&all, &arg("id"))?;
            let m = &all[id];
            Ok(json!({"id": id, "title": text(m, "title"), "body": text(m, "body")}).to_string())
        }
        a @ ("append" | "update" | "pin" | "unpin") => {
            let id = resolve(&all, &arg("id"))?.clone();
            let mut m = all[&id].clone();
            match a {
                "append" if !arg("body").is_empty() => {
                    let b = text(&m, "body");
                    m["body"] = json!(if b.is_empty() { arg("body") } else { format!("{b}\n{}", arg("body")) });
                }
                "update" if !arg("body").is_empty() || !arg("title").is_empty() => {
                    if !arg("body").is_empty() {
                        m["body"] = json!(arg("body"));
                    }
                    if !arg("title").is_empty() {
                        m["title"] = json!(arg("title"));
                    }
                }
                "pin" | "unpin" => m["pinned"] = json!(a == "pin"),
                _ => return Err(format!("{a} needs `body`{}", if a == "update" { " or `title`" } else { "" })),
            }
            m["updated"] = json!(now);
            put(&id, m.clone())?;
            Ok(json!({ a: id, "note": brief(&id, &m) }).to_string())
        }
        "delete" => {
            let id = resolve(&all, &arg("id"))?.clone();
            put(&id, Value::Null)?;
            Ok(json!({"deleted": id, "title": text(&all[&id], "title")}).to_string())
        }
        other => Err(format!("unknown action \"{other}\"")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::{own_keys, FakeHost};
    use std::sync::Mutex;

    /// The server's `/memos`: an object merged per id, `null` deletes.
    #[derive(Default)]
    struct Memos(Mutex<Map<String, Value>>);

    impl Http for Memos {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert_eq!(url, format!("{}/memos", crate::pairing::SERVER));
            assert!(headers.contains(&("Authorization", "Bearer k")));
            let mut m = self.0.lock().unwrap();
            if method == "PUT" {
                let Value::Object(u) = serde_json::from_slice(body).unwrap() else { panic!() };
                for (k, v) in u {
                    if v.is_null() {
                        m.remove(&k);
                    } else {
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

    fn v(s: Result<String, String>) -> Value {
        serde_json::from_str(&s.unwrap()).unwrap()
    }

    #[test]
    fn folders_are_not_notes() {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let (srv, h) = (Memos::default(), FakeHost::default());
        srv.0.lock().unwrap().insert("f1".into(), json!({"folder": true, "title": "Kerja", "updated": 9}));
        srv.0.lock().unwrap().insert("m1".into(), json!({"title": "Rapat kerja", "body": "x", "in": "f1", "updated": 1}));
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        assert_eq!(v(run(json!({"action": "list"})))["notes"], json!([{"id": "m1", "title": "Rapat kerja", "preview": "x"}]));
        assert_eq!(v(run(json!({"action": "search", "query": "kerja"})))["notes"].as_array().unwrap().len(), 1);
        assert!(run(json!({"action": "show", "id": "Kerja"})).is_err());
        assert!(run(json!({"action": "show", "id": "f1"})).is_err());
        run(json!({"action": "append", "id": "m1", "body": "y"})).unwrap();
        assert_eq!(srv.0.lock().unwrap()["m1"]["in"], json!("f1"), "an edit keeps the note in its folder");
    }

    #[test]
    fn notes_crud_search_pin() {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let (srv, h) = (Memos::default(), FakeHost::default());
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let id = v(run(json!({"action": "add", "title": "Ide produk", "body": "kacamata untuk tunanetra"})))["added"].as_str().unwrap().to_string();
        srv.0.lock().unwrap().insert("old".into(), json!({"title": "Rapat", "body": "budget Q1\nhire 2 orang", "updated": 1}));
        let list = v(run(json!({"action": "list"})));
        assert_eq!(list["notes"][0]["id"], json!(id), "newest first");
        assert_eq!(list["notes"][1], json!({"id": "old", "title": "Rapat", "preview": "budget Q1"}));
        run(json!({"action": "pin", "id": "rapat"})).unwrap();
        assert_eq!(v(run(json!({"action": "list"})))["notes"][0]["id"], json!("old"), "pinned on top, found by title");
        run(json!({"action": "append", "id": &id, "body": "harga < 1 juta"})).unwrap();
        assert_eq!(v(run(json!({"action": "show", "id": "Ide produk"})))["body"], json!("kacamata untuk tunanetra\nharga < 1 juta"));
        let hits = v(run(json!({"action": "search", "query": "JUTA kacamata"})));
        assert_eq!(hits["notes"].as_array().unwrap().len(), 1);
        assert_eq!(v(run(json!({"action": "search", "query": "hire"})))["notes"][0]["id"], json!("old"), "bodies are searched too");
        run(json!({"action": "update", "id": "old", "title": "Rapat Q1"})).unwrap();
        assert_eq!(srv.0.lock().unwrap()["old"]["body"], json!("budget Q1\nhire 2 orang"), "update keeps what it does not name");
        run(json!({"action": "delete", "id": &id})).unwrap();
        assert!(!srv.0.lock().unwrap().contains_key(&id));
        assert!(run(json!({"action": "show", "id": "nope"})).unwrap_err().contains("no note"));
        assert!(run(json!({"action": "add", "title": "x"})).is_err());
        assert!(run(json!({"action": "append", "id": "old"})).is_err());
        assert!(run(json!({"action": "fly"})).is_err());
        assert!(super::run(&own_keys(), &srv, &h, &json!({"action": "list"})).unwrap_err().contains("signed in"));
    }
}
