//! The user's lists (`daftar`: shopping, notes, to-do… in any language), kept on the device and, when the device
//! talks to the Sorarin server, synced with the account (`/notes`, sealed there) so every device sees the same.
//!
//! Locally all lists live under one key as `{name: [items]}`: the glasses' NVS keys are 15 bytes at most, so a key
//! per list name (any script, any length) would not fit. Lists that changed while offline are named under
//! [`PENDING`] and sent up before the next read, so a newer copy on the server never overwrites them, nor they it.
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Map, Value};

const LOCAL: &str = "daftar";
const PENDING: &str = "daftar_pending";

/// The account's lists on the Sorarin server, when this device talks to it (signed-in phone, paired glasses: the
/// session or device token is the provider key). With its own provider keys a device keeps its lists to itself.
pub fn notes_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/notes", crate::pairing::SERVER))
}

/// Where lists sync: `GET`/`PUT {url}` with `Bearer {key}`, one JSON object `{list name: [items]}`; a `PUT` replaces
/// only the lists it names.
#[derive(Clone, Copy)]
pub struct NotesSync<'a> {
    pub http: &'a dyn Http,
    pub url: &'a str,
    pub key: &'a str,
}

impl NotesSync<'_> {
    fn call(&self, method: &str, body: Option<&Value>) -> Result<Value, String> {
        let auth = format!("Bearer {}", self.key);
        let h = [("Authorization", auth.as_str()), ("User-Agent", crate::net::UA), ("Content-Type", "application/json")];
        let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
        crate::net::json_reply(self.url, self.http.send(method, self.url, &h, &body))
    }
}

pub fn spec() -> Value {
    json!({"type": "function", "function": {"name": "daftar",
        "description": "The user's own lists (shopping, notes, to-do, ideas… any name, any language), kept for them \
            and shared by all their devices. `show` before changing items by number. For \"put this on my shopping \
            list\" about something in view: look with the camera first, then add its name.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "show", "update", "remove", "clear", "delete_list", "all_lists"],
                "description": "add an item, show a list, update/remove one item, clear a list's items, delete a whole list, or name all lists."},
            "list": {"type": "string", "description": "List name as the user says it, in their language (e.g. 'shopping', 'belanja', '買い物'). Not needed for all_lists."},
            "item": {"type": "string", "description": "add: the text. update/remove: the item's number from show (1 = first) or its exact text."},
            "new_text": {"type": "string", "description": "update: the item's new text."}
        }, "required": ["action"]}}})
}

type Lists = Map<String, Value>;

fn items(lists: &Lists, name: &str) -> Vec<String> {
    lists.get(name).and_then(|v| serde_json::from_value(v.clone()).ok()).unwrap_or_default()
}

/// Lists that older builds kept one key per list (`daftar_<name>`), under the names their tool offered.
const OLDER: [&str; 3] = ["belanja", "catatan", "todo"];

fn load_lists(host: &dyn Host) -> Result<Lists, String> {
    if let Some(l) = host.load(LOCAL).and_then(|s| serde_json::from_str(&s).ok()) {
        return Ok(l);
    }
    // first run of this build: take over the older lists, pending so the account's copy cannot replace them
    let mut lists = Lists::new();
    for n in OLDER {
        let old: Vec<String> = host.load(&format!("daftar_{n}")).and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
        if !old.is_empty() {
            lists.insert(n.into(), json!(old));
        }
    }
    let mut pending = load_pending(host);
    pending.extend(lists.keys().filter(|n| !pending.contains(n)).cloned().collect::<Vec<_>>());
    save(host, PENDING, json!(pending))?;
    save(host, LOCAL, Value::Object(lists.clone()))?;
    Ok(lists)
}

fn load_pending(host: &dyn Host) -> Vec<String> {
    host.load(PENDING).and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

fn save(host: &dyn Host, key: &str, v: Value) -> Result<(), String> {
    host.store(key, &v.to_string())
}

/// Which item `which` means: its 1-based number, else its exact text (case-insensitive).
fn find(list: &[String], which: &str) -> Result<usize, String> {
    let w = which.trim();
    if let Ok(n) = w.parse::<usize>() {
        return (1..=list.len()).contains(&n).then(|| n - 1).ok_or_else(|| format!("no item {n}; the list has {}", list.len()));
    }
    list.iter()
        .position(|i| i.trim().to_lowercase() == w.to_lowercase())
        .ok_or_else(|| format!("no item \"{w}\" in the list; items: {}", json!(list)))
}

/// Brings the local copy up to date: pending lists go up first, then the account's lists come down. Offline (or
/// with something still pending) the local copy is used as is.
fn refresh(sync: &NotesSync, host: &dyn Host, lists: &mut Lists) -> Result<(), String> {
    let mut pending = load_pending(host);
    if !pending.is_empty() {
        let up: Lists = pending.iter().map(|n| (n.clone(), json!(items(lists, n)))).collect();
        if sync.call("PUT", Some(&Value::Object(up))).is_err() {
            return Ok(());
        }
        pending.clear();
        save(host, PENDING, json!(pending))?;
    }
    if let Ok(Value::Object(remote)) = sync.call("GET", None) {
        *lists = remote;
        save(host, LOCAL, Value::Object(lists.clone()))?;
    }
    Ok(())
}

/// Runs one `daftar` call; the reply is JSON for the model to put into the user's words.
pub fn run(sync: Option<NotesSync>, host: &dyn Host, action: &str, list: &str, item: &str, new_text: &str) -> Result<String, String> {
    let mut lists = load_lists(host)?;
    if let Some(s) = &sync {
        refresh(s, host, &mut lists)?;
    }
    if action == "all_lists" {
        let names: Map<String, Value> =
            lists.iter().filter_map(|(n, v)| v.as_array().filter(|a| !a.is_empty()).map(|a| (n.clone(), json!(a.len())))).collect();
        return Ok(json!({"lists": names}).to_string());
    }
    let name = list.trim().to_lowercase();
    if name.is_empty() {
        return Err("`list` is required".into());
    }
    let mut cur = items(&lists, &name);
    let shown = |cur: &[String]| json!({"list": name, "items": cur});
    let reply = match action {
        "show" => return Ok(shown(&cur).to_string()),
        "add" if !item.trim().is_empty() => {
            cur.push(item.trim().to_string());
            json!({"added": item.trim(), "list": name, "items": cur})
        }
        "update" if !new_text.trim().is_empty() => {
            let i = find(&cur, item)?;
            let old = std::mem::replace(&mut cur[i], new_text.trim().to_string());
            json!({"updated": old, "to": new_text.trim(), "list": name, "items": cur})
        }
        "remove" => {
            let i = find(&cur, item)?;
            let gone = cur.remove(i);
            json!({"removed": gone, "list": name, "items": cur})
        }
        "clear" => {
            cur.clear();
            json!({"cleared": name})
        }
        "delete_list" => {
            cur.clear();
            json!({"deleted_list": name})
        }
        "add" => return Err("add needs `item`".into()),
        "update" => return Err("update needs `item` and `new_text`".into()),
        _ => return Err(format!("unknown action {action}")),
    };
    // an empty list is a deleted one (the server keeps `name: []`, which no listing shows)
    if action == "delete_list" {
        lists.remove(&name);
    } else {
        lists.insert(name.clone(), json!(cur));
    }
    save(host, LOCAL, Value::Object(lists.clone()))?;
    let mut reply = reply;
    if let Some(s) = &sync {
        if s.call("PUT", Some(&json!({ name.as_str(): cur }))).is_err() {
            let mut pending = load_pending(host);
            if !pending.contains(&name) {
                pending.push(name);
            }
            save(host, PENDING, json!(pending))?;
            reply["synced"] = json!(false); // kept on this device, sent with the next call that reaches the server
        }
    }
    Ok(reply.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::FakeHost;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Mutex;

    fn v(s: Result<String, String>) -> Value {
        serde_json::from_str(&s.unwrap()).unwrap()
    }

    #[test]
    fn crud_on_one_device() {
        let h = FakeHost::default();
        let run = |a: &str, l: &str, i: &str, n: &str| run(None, &h, a, l, i, n);
        assert_eq!(v(run("show", "Belanja", "", ""))["items"], json!([]));
        run("add", "belanja", "susu", "").unwrap();
        run("add", "belanja", "Sushi", "").unwrap();
        run("add", "belanja", "telur", "").unwrap();
        assert_eq!(v(run("show", "BELANJA", "", ""))["items"], json!(["susu", "Sushi", "telur"]), "names are case-insensitive");
        let r = v(run("update", "belanja", "1", "susu 2 liter"));
        assert_eq!((r["updated"].clone(), r["to"].clone()), (json!("susu"), json!("susu 2 liter")));
        run("update", "belanja", "TELUR", "telur ayam").unwrap();
        // "su" is not an item: nothing is removed by a partial match
        assert!(run("remove", "belanja", "su", "").is_err());
        assert_eq!(v(run("remove", "belanja", "sushi", ""))["items"], json!(["susu 2 liter", "telur ayam"]));
        assert_eq!(v(run("remove", "belanja", "2", ""))["items"], json!(["susu 2 liter"]));
        assert!(run("remove", "belanja", "5", "").unwrap_err().contains("no item 5"));
        assert!(run("add", "belanja", " ", "").is_err());
        assert!(run("update", "belanja", "1", "").is_err());
        assert!(run("show", "", "", "").is_err());
        assert!(run("fly", "belanja", "", "").is_err());
    }

    #[test]
    fn lists_from_older_builds_are_kept_and_synced() {
        let srv = NotesServer::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok" });
        let h = FakeHost::default();
        h.store("daftar_belanja", "[\"susu\"]").unwrap(); // older builds: one key per list
        h.store("daftar_todo", "[]").unwrap();
        assert_eq!(v(run(s, &h, "show", "belanja", "", ""))["items"], json!(["susu"]), "not replaced by the empty account");
        assert_eq!(srv.notes.lock().unwrap()["belanja"], json!(["susu"]), "and sent up");
        h.store("daftar_belanja", "[\"lama\"]").unwrap();
        assert_eq!(v(run(s, &h, "show", "belanja", "", ""))["items"], json!(["susu"]), "imported once");
    }

    #[test]
    fn many_lists_any_language() {
        let h = FakeHost::default();
        let run = |a: &str, l: &str, i: &str| run(None, &h, a, l, i, "");
        run("add", "買い物リスト", "牛乳").unwrap();
        run("add", "to-do", "call mom").unwrap();
        run("add", "catatan", "ide: kacamata").unwrap();
        assert_eq!(v(run("all_lists", "", ""))["lists"], json!({"買い物リスト": 1, "to-do": 1, "catatan": 1}));
        run("clear", "to-do", "").unwrap();
        run("delete_list", "catatan", "").unwrap();
        assert_eq!(v(run("all_lists", "", ""))["lists"], json!({"買い物リスト": 1}), "empty and deleted lists are not listed");
        assert_eq!(v(run("show", "買い物リスト", ""))["items"], json!(["牛乳"]));
        let keys: Vec<String> = h.kv.lock().unwrap().keys().cloned().collect();
        assert!(keys.iter().all(|k| k.len() <= 15 && k.is_ascii()), "fits the glasses' NVS keys: {keys:?}");
    }

    /// The Sorarin server's `/notes`: one object merged per key; `down` makes every call fail.
    #[derive(Default)]
    struct NotesServer {
        notes: Mutex<Lists>,
        down: AtomicBool,
    }

    impl Http for NotesServer {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert_eq!(url, "https://srv/notes");
            assert!(headers.contains(&("Authorization", "Bearer tok")));
            if self.down.load(Ordering::Relaxed) {
                return Err("offline".into());
            }
            let mut n = self.notes.lock().unwrap();
            if method == "PUT" {
                let Value::Object(u) = serde_json::from_slice(body).unwrap() else { panic!("object") };
                n.extend(u);
            }
            Ok((200, Value::Object(n.clone()).to_string().into_bytes()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn lists_follow_the_account_across_devices() {
        let srv = NotesServer::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok" });
        let (glasses, phone) = (FakeHost::default(), FakeHost::default());
        run(s, &glasses, "add", "belanja", "susu", "").unwrap();
        assert_eq!(v(run(s, &phone, "show", "belanja", "", ""))["items"], json!(["susu"]));
        run(s, &phone, "add", "belanja", "telur", "").unwrap();
        // the glasses' older copy must not overwrite the phone's change
        assert_eq!(v(run(s, &glasses, "show", "belanja", "", ""))["items"], json!(["susu", "telur"]));
        run(s, &glasses, "update", "belanja", "2", "telur ayam").unwrap();
        run(s, &phone, "add", "todo", "bayar listrik", "").unwrap();
        assert_eq!(v(run(s, &glasses, "all_lists", "", "", ""))["lists"], json!({"belanja": 2, "todo": 1}));
        run(s, &glasses, "delete_list", "todo", "", "").unwrap();
        assert_eq!(v(run(s, &phone, "all_lists", "", "", ""))["lists"], json!({"belanja": 2}));
        assert_eq!(srv.notes.lock().unwrap()["belanja"], json!(["susu", "telur ayam"]));
    }

    #[test]
    fn offline_changes_are_kept_and_sent_later() {
        let srv = NotesServer::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok" });
        let (glasses, phone) = (FakeHost::default(), FakeHost::default());
        run(s, &glasses, "add", "belanja", "susu", "").unwrap();
        srv.down.store(true, Ordering::Relaxed);
        let r = v(run(s, &glasses, "add", "belanja", "telur", ""));
        assert_eq!(r["synced"], json!(false));
        assert_eq!(v(run(s, &glasses, "show", "belanja", "", ""))["items"], json!(["susu", "telur"]), "offline: this device's copy");
        srv.down.store(false, Ordering::Relaxed);
        run(s, &phone, "add", "todo", "x", "").unwrap();
        // back online: the pending list goes up before anything comes down, so "telur" is not lost
        assert_eq!(v(run(s, &glasses, "show", "belanja", "", ""))["items"], json!(["susu", "telur"]));
        assert_eq!(v(run(s, &phone, "show", "belanja", "", ""))["items"], json!(["susu", "telur"]));
        assert_eq!(v(run(s, &glasses, "show", "todo", "", ""))["items"], json!(["x"]), "and the phone's list came down");
    }

    #[test]
    fn sync_only_through_the_sorarin_server() {
        let mut cfg = crate::config::parse_config(
            "LLM_PROVIDER=OPENROUTER\nOPENROUTER_BASE_URL=https://x\nOPENROUTER_API_KEY=k\nOPENROUTER_MODEL=m\nTAVILY_API_KEY=t\n\
             LOKASI=a\nWAKE_WORD=w\nSTT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g\nGROQ_API_KEY=k\nGROQ_STT_MODEL=s\n",
        )
        .unwrap();
        cfg.llm.url = "https://openrouter.ai/api/v1".into();
        assert!(notes_url(&cfg).is_none(), "own provider keys: lists stay on the device");
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        assert_eq!(notes_url(&cfg).unwrap(), format!("{}/notes", crate::pairing::SERVER));
    }
}
