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
            things to remember), on all their devices, kept in folders that can nest. Not for to-do items with check \
            boxes (that is `daftar`). list shows every note (newest first, pinned on top) with its folder path, or one \
            folder's notes and sub-folders; folders lists every folder path; search finds words in titles and bodies \
            of all notes; show reads one in full; add makes a note (in `folder`, created when missing); append adds a \
            line; update replaces title and/or body; move puts a note (`id`) or a folder (`path`) into `folder` \
            (\"\" = the top); folder_add / folder_rename / folder_delete manage folders (a deleted folder's contents \
            move up). A name that fits several notes or folders comes back as an error listing them: ask the user \
            which one.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "list", "folders", "search", "show", "append", "update", "pin", "unpin", "move",
                "delete", "folder_add", "folder_rename", "folder_delete"]},
            "id": s("show/append/update/pin/unpin/move/delete: the note's id from list or search, or its exact title."),
            "title": s("add/update: optional title, in the user's words."),
            "body": s("add/update: the text. append: the line to add."),
            "folder": s("list: a folder path to look in (\"Kerja/Proyek\"). add: where the new note goes. move: where to put it (\"\" = the top)."),
            "path": s("move (a folder)/folder_add/folder_rename/folder_delete: the folder's path, e.g. \"Kerja/Proyek\"."),
            "name": s("folder_rename: the new name."),
            "query": s("search: words to look for.")
        }, "required": ["action"]}}})
}

fn call(http: &dyn Http, url: &str, key: &str, method: &str, body: Option<&Value>) -> Result<Map<String, Value>, String> {
    let auth = format!("Bearer {key}");
    let h = [("Authorization", auth.as_str()), ("User-Agent", crate::net::UA), ("Content-Type", "application/json"), ("Accept", "application/json")];
    let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
    match crate::net::json_reply(url, http.send(method, url, &h, &body))? {
        Value::Object(m) => Ok(m),
        _ => Err("notes: unexpected reply".into()),
    }
}

fn text(m: &Value, k: &str) -> String {
    m[k].as_str().unwrap_or("").to_string()
}

fn is_folder(m: &Value) -> bool {
    m["folder"] == json!(true)
}

/// The folder `m` sits in: its `in` when that is a folder, else the top (a parent deleted on another device, or a
/// loop of folders moved into each other, shows at the top as in the app).
fn parent<'a>(all: &'a Map<String, Value>, m: &Value) -> Option<&'a str> {
    let (p, f) = all.get_key_value(m["in"].as_str()?)?;
    if !is_folder(f) {
        return None;
    }
    let p = p.as_str();
    let (mut at, mut steps) = (Some(p), 0);
    while let Some(id) = at {
        if std::ptr::eq(&all[id], m) || steps > all.len() {
            return None;
        }
        at = all[id]["in"].as_str().filter(|q| all.get(*q).is_some_and(is_folder));
        steps += 1;
    }
    Some(p)
}

/// A folder's path from the top, `"Kerja/Proyek"`; `""` for the top.
fn path(all: &Map<String, Value>, folder: Option<&str>) -> String {
    let mut parts = vec![];
    let mut at = folder;
    while let Some(id) = at.filter(|_| parts.len() <= all.len()) {
        parts.push(text(&all[id], "title"));
        at = parent(all, &all[id]);
    }
    parts.reverse();
    parts.join("/")
}

/// The folder a path names (`""` = the top, None); each step matched by name in any case.
fn find_folder(all: &Map<String, Value>, p: &str) -> Result<Option<String>, String> {
    let mut at: Option<String> = None;
    for step in p.split('/').map(str::trim).filter(|s| !s.is_empty()) {
        let hits: Vec<&String> = all
            .iter()
            .filter(|(_, m)| is_folder(m) && parent(all, m) == at.as_deref() && text(m, "title").trim().eq_ignore_ascii_case(step))
            .map(|(k, _)| k)
            .collect();
        at = match hits.as_slice() {
            [one] => Some((*one).clone()),
            [] => return Err(format!("no folder \"{p}\"; use folders for the paths")),
            _ => return Err(format!("several folders named \"{step}\" in \"{}\"; ask the user which one", path(all, at.as_deref()))),
        };
    }
    Ok(at)
}

/// A line for list/search: id, title, the start of the body, its folder path, pinned.
fn brief(all: &Map<String, Value>, id: &str, m: &Value) -> Value {
    let body = text(m, "body");
    let preview: String = body.lines().next().unwrap_or("").chars().take(80).collect();
    let mut o = json!({"id": id, "title": text(m, "title"), "preview": preview});
    let folder = path(all, parent(all, m));
    if !folder.is_empty() {
        o["folder"] = json!(folder);
    }
    if m["pinned"] == json!(true) {
        o["pinned"] = json!(true);
    }
    o
}

/// The notes (not folders), pinned first, then newest first.
fn ordered(all: &Map<String, Value>) -> Vec<(&String, &Value)> {
    let mut v: Vec<_> = all.iter().filter(|(_, m)| !is_folder(m)).collect();
    v.sort_by_key(|(_, m)| (m["pinned"] != json!(true), std::cmp::Reverse(m["updated"].as_u64().unwrap_or(0))));
    v
}

/// The note `which` names: an id, else a title (any case); several with that title is an error to ask about.
fn resolve<'a>(all: &'a Map<String, Value>, which: &str) -> Result<&'a String, String> {
    let w = which.trim();
    if let Some((k, m)) = all.get_key_value(w) {
        if !is_folder(m) {
            return Ok(k);
        }
    }
    let hits: Vec<(&String, &Value)> = ordered(all).into_iter().filter(|(_, m)| text(m, "title").trim().eq_ignore_ascii_case(w)).collect();
    match hits.as_slice() {
        [(k, _)] => Ok(k),
        [] => Err(format!("no note \"{w}\"; use list or search for its id")),
        _ => Err(format!(
            "several notes are titled \"{w}\": {}; ask the user which one",
            hits.iter().map(|(k, m)| format!("{k} (in {})", match path(all, parent(all, m)) { p if p.is_empty() => "the top".into(), p => p })).collect::<Vec<_>>().join(", ")
        )),
    }
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    // shortcut: notes need the server (no offline copy like `daftar`), add one if glasses go offline a lot
    let url = memos_url(cfg).ok_or("notes work only when signed in to Sora (not with own API keys)")?;
    let key = &cfg.llm.key;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let now = host.now().map_or(0, |(t, _, _)| t.max(0) as u64);
    let put = |update: Map<String, Value>| call(http, &url, key, "PUT", Some(&Value::Object(update)));
    let one = |id: &str, memo: Value| put(Map::from_iter([(id.to_string(), memo)]));
    let action = arg("action");
    let all = call(http, &url, key, "GET", None)?;
    // unique enough across devices: the time plus a few characters of the text
    let new_id = |p: &str, seed: &str, i: usize| {
        let tag: u32 = seed.bytes().fold(i as u32, |h, b| h.wrapping_mul(31).wrapping_add(b as u32)) % 10_000;
        format!("{p}{now}_{tag}")
    };
    // the folders of `p` that are missing, made along the way: (the folder's id, new entries, their paths)
    let ensure = |p: &str| -> Result<(Option<String>, Map<String, Value>, Vec<String>), String> {
        let (mut at, mut made, mut paths, mut sofar) = (None::<String>, Map::new(), vec![], String::new());
        for (i, step) in p.split('/').map(str::trim).filter(|s| !s.is_empty()).enumerate() {
            sofar = if sofar.is_empty() { step.to_string() } else { format!("{sofar}/{step}") };
            let existing = if made.is_empty() {
                match find_folder(&all, &sofar) {
                    Ok(f) => f,
                    Err(e) if e.contains("ask the user") => return Err(e), // two folders with that name: which one?
                    Err(_) => None,
                }
            } else {
                None
            };
            at = Some(match existing {
                Some(id) => id,
                None => {
                    let id = new_id("f", &sofar, i);
                    let mut f = json!({"folder": true, "title": step, "updated": now});
                    if let Some(a) = &at {
                        f["in"] = json!(a);
                    }
                    made.insert(id.clone(), f);
                    paths.push(sofar.clone());
                    id
                }
            });
        }
        Ok((at, made, paths))
    };
    let set_in = |m: &mut Value, folder: &Option<String>| match folder {
        Some(f) => m["in"] = json!(f),
        None => _ = m.as_object_mut().map(|o| o.remove("in")),
    };
    match action.as_str() {
        "add" => {
            let body = arg("body");
            if body.is_empty() {
                return Err("add needs `body`".into());
            }
            let (folder, mut update, created) = ensure(&arg("folder"))?;
            let id = new_id("n", &body, 0);
            let mut memo = json!({"body": body, "updated": now});
            if !arg("title").is_empty() {
                memo["title"] = json!(arg("title"));
            }
            set_in(&mut memo, &folder);
            update.insert(id.clone(), memo);
            put(update)?;
            Ok(json!({"added": id, "title": arg("title"), "folder": arg("folder"), "created_folders": created}).to_string())
        }
        "list" => {
            if args.get("folder").is_none_or(|f| f.as_str().is_none_or(|f| f.trim().is_empty())) {
                return Ok(json!({"notes": ordered(&all).into_iter().map(|(k, m)| brief(&all, k, m)).collect::<Vec<_>>()}).to_string());
            }
            let folder = find_folder(&all, &arg("folder"))?;
            let notes: Vec<Value> = ordered(&all).into_iter().filter(|(_, m)| parent(&all, m) == folder.as_deref()).map(|(k, m)| brief(&all, k, m)).collect();
            let mut subs: Vec<String> = all.values().filter(|m| is_folder(m) && parent(&all, m) == folder.as_deref()).map(|m| text(m, "title")).collect();
            subs.sort_by_key(|t| t.to_lowercase());
            Ok(json!({"folder": path(&all, folder.as_deref()), "notes": notes, "folders": subs}).to_string())
        }
        "folders" => {
            let mut fs: Vec<(String, usize)> = all
                .iter()
                .filter(|(_, m)| is_folder(m))
                .map(|(k, _)| (path(&all, Some(k)), all.values().filter(|m| !is_folder(m) && parent(&all, m) == Some(k.as_str())).count()))
                .collect();
            fs.sort_by_key(|(p, _)| p.to_lowercase());
            Ok(json!({"folders": fs.into_iter().map(|(p, n)| json!({"path": p, "notes": n})).collect::<Vec<_>>()}).to_string())
        }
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
                .map(|(k, m)| brief(&all, k, m))
                .collect();
            Ok(json!({"query": arg("query"), "notes": hits}).to_string())
        }
        "show" => {
            let id = resolve(&all, &arg("id"))?;
            let m = &all[id];
            Ok(json!({"id": id, "title": text(m, "title"), "body": text(m, "body"), "folder": path(&all, parent(&all, m))}).to_string())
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
            one(&id, m.clone())?;
            Ok(json!({ a: id, "note": brief(&all, &id, &m) }).to_string())
        }
        "move" => {
            if args.get("folder").and_then(Value::as_str).is_none() {
                return Err("move needs `folder` (\"\" = the top)".into());
            }
            let (to, mut update, created) = ensure(&arg("folder"))?;
            let id = if arg("path").is_empty() {
                resolve(&all, &arg("id"))?.clone()
            } else {
                let f = find_folder(&all, &arg("path"))?.ok_or("the top cannot be moved")?;
                // `to` inside the folder being moved (or the folder itself)? Folders made for this move count too.
                let (mut at, mut steps) = (to.clone(), 0);
                while let Some(x) = at.filter(|_| steps <= all.len() + update.len()) {
                    if x == f {
                        return Err("a folder cannot go inside itself".into());
                    }
                    at = update.get(&x).or_else(|| all.get(&x)).and_then(|m| m["in"].as_str()).map(str::to_string);
                    steps += 1;
                }
                f
            };
            let mut m = all[&id].clone(); // moving is not an edit: `updated` stays
            set_in(&mut m, &to);
            update.insert(id.clone(), m);
            put(update)?;
            Ok(json!({"moved": id, "to": arg("folder"), "created_folders": created}).to_string())
        }
        "folder_add" => {
            if arg("path").is_empty() {
                return Err("folder_add needs `path`".into());
            }
            let (_, update, created) = ensure(&arg("path"))?;
            if !update.is_empty() {
                put(update)?;
            }
            Ok(json!({"created_folders": created}).to_string())
        }
        "folder_rename" => {
            let f = find_folder(&all, &arg("path"))?.ok_or("the top has no name")?;
            if arg("name").is_empty() {
                return Err("folder_rename needs `name`".into());
            }
            let mut m = all[&f].clone();
            m["title"] = json!(arg("name"));
            one(&f, m)?;
            Ok(json!({"renamed": arg("path"), "to": arg("name")}).to_string())
        }
        "folder_delete" => {
            let f = find_folder(&all, &arg("path"))?.ok_or("the top cannot be deleted")?;
            let up = parent(&all, &all[&f]).map(str::to_string);
            let mut update = Map::from_iter([(f.clone(), Value::Null)]);
            for (k, m) in all.iter().filter(|(_, m)| parent(&all, m) == Some(f.as_str())) {
                let mut m = m.clone();
                set_in(&mut m, &up);
                update.insert(k.clone(), m);
            }
            let moved = update.len() - 1;
            put(update)?;
            Ok(json!({"deleted_folder": arg("path"), "moved_up": moved}).to_string())
        }
        "delete" => {
            let id = resolve(&all, &arg("id"))?.clone();
            one(&id, Value::Null)?;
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
            // the framework answers a refusal as JSON only when asked: `message` puts it in the error line
            assert!(headers.contains(&("Accept", "application/json")));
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

    fn tree() -> (Config, Memos, FakeHost) {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let srv = Memos::default();
        {
            let mut m = srv.0.lock().unwrap();
            m.insert("fk".into(), json!({"folder": true, "title": "Kerja", "updated": 1}));
            m.insert("fp".into(), json!({"folder": true, "title": "Proyek", "in": "fk", "updated": 1}));
            m.insert("n1".into(), json!({"title": "Rapat", "body": "budget", "in": "fp", "updated": 3}));
            m.insert("n2".into(), json!({"title": "Rapat", "body": "keluarga", "updated": 2}));
            m.insert("n3".into(), json!({"title": "Laporan", "body": "x", "in": "fk", "updated": 1}));
        }
        (cfg, srv, FakeHost::default())
    }

    #[test]
    fn notes_show_where_they_live_and_folders_can_be_listed() {
        let (cfg, srv, h) = tree();
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let all = v(run(json!({"action": "list"})))["notes"].clone();
        assert_eq!(all.as_array().unwrap().len(), 3, "every note, at any depth");
        assert_eq!(all[0], json!({"id": "n1", "title": "Rapat", "preview": "budget", "folder": "Kerja/Proyek"}));
        assert_eq!(all[1].get("folder"), None, "a top-level note has no folder");
        let kerja = v(run(json!({"action": "list", "folder": "kerja"})));
        assert_eq!(kerja["notes"].as_array().unwrap().iter().map(|n| n["id"].clone()).collect::<Vec<_>>(), vec![json!("n3")]);
        assert_eq!(kerja["folders"], json!(["Proyek"]));
        assert_eq!(v(run(json!({"action": "list", "folder": "KERJA/proyek"})))["notes"][0]["id"], json!("n1"), "paths match in any case");
        assert_eq!(v(run(json!({"action": "folders"})))["folders"], json!([{"path": "Kerja", "notes": 1}, {"path": "Kerja/Proyek", "notes": 1}]));
        assert!(run(json!({"action": "list", "folder": "Nope"})).unwrap_err().contains("no folder"));
    }

    #[test]
    fn two_folders_with_one_name_ask_which_instead_of_making_a_third() {
        let (cfg, srv, h) = tree();
        srv.0.lock().unwrap().insert("fd".into(), json!({"folder": true, "title": "kerja", "updated": 1}));
        let err = run(&cfg, &srv, &h, &json!({"action": "add", "body": "x", "folder": "Kerja"})).unwrap_err();
        assert!(err.contains("ask the user"), "{err}");
        assert_eq!(srv.0.lock().unwrap().len(), 6, "nothing made");
    }

    #[test]
    fn a_title_shared_by_two_notes_asks_which() {
        let (cfg, srv, h) = tree();
        let err = run(&cfg, &srv, &h, &json!({"action": "show", "id": "rapat"})).unwrap_err();
        assert!(err.contains("n1") && err.contains("Kerja/Proyek") && err.contains("n2") && err.contains("ask the user"), "{err}");
        assert_eq!(v(run(&cfg, &srv, &h, &json!({"action": "show", "id": "n2"})))["body"], json!("keluarga"));
    }

    #[test]
    fn notes_and_folders_are_made_and_tidied() {
        let (cfg, srv, h) = tree();
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let added = v(run(json!({"action": "add", "body": "ide", "folder": "Ide/Baru"})));
        assert_eq!(added["created_folders"], json!(["Ide", "Ide/Baru"]));
        let id = added["added"].as_str().unwrap().to_string();
        assert_eq!(v(run(json!({"action": "show", "id": &id})))["folder"], json!("Ide/Baru"));
        assert_eq!(v(run(json!({"action": "add", "body": "lagi", "folder": "kerja"})))["created_folders"], json!([]), "an existing folder is reused");
        run(json!({"action": "move", "id": &id, "folder": ""})).unwrap();
        assert_eq!(srv.0.lock().unwrap()[&id].get("in"), None, "moved to the top");
        run(json!({"action": "move", "id": "n3", "folder": "Kerja/Proyek"})).unwrap();
        assert_eq!(srv.0.lock().unwrap()["n3"]["in"], json!("fp"));
        assert_eq!(srv.0.lock().unwrap()["n3"]["updated"], json!(1), "moving is not an edit");
        assert!(run(json!({"action": "move", "path": "Kerja", "folder": "Kerja/Proyek"})).unwrap_err().contains("inside itself"));
        assert!(run(json!({"action": "move", "path": "Kerja", "folder": "Kerja/Baru"})).unwrap_err().contains("inside itself"), "nor into a folder made for the move");
        assert!(!srv.0.lock().unwrap().values().any(|m| m["title"] == json!("Baru") && m["in"] == json!("fk")), "nothing saved");
        run(json!({"action": "folder_add", "path": "Pribadi"})).unwrap();
        run(json!({"action": "folder_rename", "path": "kerja/proyek", "name": "Proyek A"})).unwrap();
        assert_eq!(srv.0.lock().unwrap()["fp"]["title"], json!("Proyek A"));
        run(json!({"action": "folder_delete", "path": "Kerja"})).unwrap();
        let m = srv.0.lock().unwrap();
        assert!(!m.contains_key("fk"));
        assert_eq!((m["fp"].get("in"), m["fp"]["title"].clone()), (None, json!("Proyek A")), "its contents move up");
        assert_eq!(m["n1"]["in"], json!("fp"), "deeper notes stay in their folder");
    }

    #[test]
    fn folders_are_not_notes() {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let (srv, h) = (Memos::default(), FakeHost::default());
        srv.0.lock().unwrap().insert("f1".into(), json!({"folder": true, "title": "Kerja", "updated": 9}));
        srv.0.lock().unwrap().insert("m1".into(), json!({"title": "Rapat kerja", "body": "x", "in": "f1", "updated": 1}));
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        assert_eq!(v(run(json!({"action": "list"})))["notes"], json!([{"id": "m1", "title": "Rapat kerja", "preview": "x", "folder": "Kerja"}]));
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
