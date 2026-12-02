//! The Google tools the account installed in the Integrasi marketplace (specs/010-integrations-marketplace).
//! Installs, grants and health live on the Sorarin server; this module only offers the model the tools that are
//! installed and forwards their calls to `/integrations/*`. Signed out (own API keys) none is offered.
use crate::config::Config;
use crate::lists::{find_item, notes_url, Att, NotesSync};
use crate::net::UA;
use crate::tools::ToolOut;
use crate::{Host, Http};
use serde_json::{json, Value};

pub const CALENDAR: &str = "calendar";
pub const SHEETS: &str = "sheets";
pub const DOCS: &str = "docs";
pub const DRIVE: &str = "drive";
pub const GMAIL: &str = "gmail";
/// Every tool, in the order the Integrasi page lists them.
pub const ALL: [&str; 5] = [CALENDAR, SHEETS, DOCS, DRIVE, GMAIL];

const SHEETS_CREATE: &str = "sheets_create";
const SHEETS_APPEND: &str = "sheets_append";
const SHEETS_READ: &str = "sheets_read";
const DOCS_CREATE: &str = "docs_create";
const DOCS_APPEND: &str = "docs_append";
const DOCS_READ: &str = "docs_read";
const DRIVE_SAVE: &str = "drive_save";
const DRIVE_LIST: &str = "drive_list";
const GMAIL_DRAFT: &str = "gmail_draft";
const GMAIL_SEND: &str = "gmail_send";
const TOOLS: [&str; 10] =
    [SHEETS_CREATE, SHEETS_APPEND, SHEETS_READ, DOCS_CREATE, DOCS_APPEND, DOCS_READ, DRIVE_SAVE, DRIVE_LIST, GMAIL_DRAFT, GMAIL_SEND];

/// The Sorarin server, when this device talks to it (like [`crate::calendar::agenda_url`]).
fn server(cfg: &Config) -> Option<&'static str> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then_some(crate::pairing::SERVER)
}

fn label(id: &str) -> &'static str {
    match id {
        CALENDAR => "Google Calendar",
        SHEETS => "Google Sheets",
        DOCS => "Google Docs",
        DRIVE => "Google Drive",
        _ => "Gmail",
    }
}

/// The ids `GET /integrations` says are installed; empty when signed out. `Err` = offline: ask again next turn.
pub fn installed_ids(cfg: &Config, http: &dyn Http) -> Result<Vec<String>, String> {
    let Some(base) = server(cfg) else { return Ok(vec![]) };
    let v = get(cfg, http, &format!("{base}/integrations"))?;
    Ok(v["tools"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|t| t.get("installed").and_then(Value::as_bool) == Some(true))
        .filter_map(|t| t["id"].as_str().map(str::to_string))
        .collect())
}

/// True when `name` is one of this module's tools (not the account's `kalender`).
pub fn handles(name: &str) -> bool {
    TOOLS.contains(&name)
}

/// True when the server refused a tool call because the tool is not installed (or needs reconnecting).
pub fn needs_refresh(err: &str) -> bool {
    err.contains("HTTP 409")
}

/// The model-facing specs of the installed tools, in a stable order.
pub fn specs(installed: &[String]) -> Vec<Value> {
    let on = |id: &str| installed.iter().any(|i| i.as_str() == id);
    let s = |d: &str| json!({"type": "string", "description": d});
    let rows = json!({"type": "array", "description": "Rows: each an array of cell values (strings or numbers).",
        "items": {"type": "array", "items": {"type": ["string", "number"]}}});
    let f = |name: &str, desc: &str, params: Value| json!({"type": "function", "function": {"name": name, "description": desc, "parameters": params}});
    let mut v = vec![];
    if on(SHEETS) {
        v.push(f(SHEETS_CREATE, "Create a Google Spreadsheet in the user's Drive (in the Sora folder) with a title and optional rows. Returns id, name and url: give the name and the link in the reply.",
            json!({"type": "object", "properties": {"title": s("Spreadsheet title, in the user's words."), "rows": rows}, "required": ["title"]})));
        v.push(f(SHEETS_APPEND, "Add rows to a spreadsheet Sora created (the id from sheets_create, sheets_read or drive_list).",
            json!({"type": "object", "properties": {"id": s("The spreadsheet id."), "rows": rows}, "required": ["id", "rows"]})));
        v.push(f(SHEETS_READ, "Read the rows of a spreadsheet Sora created.",
            json!({"type": "object", "properties": {"id": s("The spreadsheet id.")}, "required": ["id"]})));
    }
    if on(DOCS) {
        v.push(f(DOCS_CREATE, "Create a Google Doc in the user's Drive (in the Sora folder) with a title and text. Returns id, name and url: give the name and the link in the reply.",
            json!({"type": "object", "properties": {"title": s("Document title, in the user's words."), "text": s("The document's text.")}, "required": ["title"]})));
        v.push(f(DOCS_APPEND, "Append text to the end of a document Sora created.",
            json!({"type": "object", "properties": {"id": s("The document id."), "text": s("The text to append.")}, "required": ["id", "text"]})));
        v.push(f(DOCS_READ, "Read the text of a document Sora created.",
            json!({"type": "object", "properties": {"id": s("The document id.")}, "required": ["id"]})));
    }
    if on(DRIVE) {
        v.push(f(DRIVE_SAVE, "Save a file from the conversation (an attachment of a to-do item) into the user's Drive, in the Sora folder. Returns id, name and url: give the name and the link in the reply.",
            json!({"type": "object", "properties": {
                "list": s("The to-do list holding the task with the attachment."),
                "item": s("The task: its number from the list or its text."),
                "sub": s("The subtask, when the attachment is inside one."),
                "lampiran": s("The attachment's name, when the task has more than one."),
                "name": s("Optional file name in Drive (default: the attachment's name).")
            }, "required": ["list", "item"]})));
        v.push(f(DRIVE_LIST, "List every file Sora saved in the user's Drive (spreadsheets, documents, Drive files), newest first.",
            json!({"type": "object", "properties": {}})));
    }
    if on(GMAIL) {
        v.push(f(GMAIL_DRAFT, "Draft an email from the user's address. Sends nothing: returns the recipient, subject, body and a draft id. Show them to the user and send only after the user clearly says yes.",
            json!({"type": "object", "properties": {
                "to": {"type": "array", "items": {"type": "string"}, "description": "Recipient addresses."},
                "subject": s("The subject."), "body": s("The email's text.")
            }, "required": ["to", "subject", "body"]})));
        v.push(f(GMAIL_SEND, "Send the email that gmail_draft prepared. Call it ONLY after the user explicitly agreed to that recipient, subject and body in this conversation, with confirmed=true and the exact draft id.",
            json!({"type": "object", "properties": {
                "to": {"type": "array", "items": {"type": "string"}},
                "subject": s("The subject, exactly as drafted."), "body": s("The body, exactly as drafted."),
                "draft": s("The draft id gmail_draft returned."),
                "confirmed": {"type": "boolean", "description": "true only after the user said yes in this conversation."}
            }, "required": ["to", "subject", "body", "draft", "confirmed"]})));
    }
    v
}

/// The prompt line naming what is installed and what is not, so an uninstalled ability is refused plainly.
pub fn prompt_line(installed: &[String]) -> String {
    let on = |id: &str| installed.iter().any(|i| i.as_str() == id);
    let have: Vec<&str> = ALL.iter().copied().filter(|id| on(id)).map(label).collect();
    let missing: Vec<&str> = ALL.iter().copied().filter(|id| !on(id)).map(label).collect();
    let mut line = format!(
        "Integrasi Google yang terpasang: {}. Belum dipasang: {}. Kalau pengguna meminta sesuatu yang hanya bisa dilakukan tool yang belum dipasang, bilang terus terang bahwa tool itu belum dipasang dan bisa dipasang di Integrasi (menu di aplikasi), jangan mencoba memakainya.",
        if have.is_empty() { "belum ada".to_string() } else { have.join(", ") },
        if missing.is_empty() { "tidak ada".to_string() } else { missing.join(", ") },
    );
    if installed.iter().any(|i| i == GMAIL) {
        line.push_str(
            " Gmail hanya untuk mengirim email: pakai gmail_draft dulu, lalu gmail_send hanya setelah pengguna menyetujui penerima, subjek dan isinya; kamu tidak bisa membaca, mencari atau meringkas email.",
        );
    }
    line
}

/// Runs one of this module's tools. The server decides health (409 `integration_needs_reconnect`) and which files
/// are Sora's (404 `integration_file_unknown`); both come back as `Err` and the model says it plainly.
pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, name: &str, args: &Value) -> Result<ToolOut, String> {
    let base = server(cfg).ok_or("integrasi hanya bisa dipakai saat masuk ke akun Sora")?;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let rows = || if args["rows"].is_array() { args["rows"].clone() } else { json!([]) };
    let tool = |path: &str, body: Value| post(cfg, http, &format!("{base}{path}"), &body);
    match name {
        SHEETS_CREATE => tool("/integrations/sheets", json!({"title": arg("title"), "rows": rows()})),
        SHEETS_APPEND => tool(&format!("/integrations/sheets/{}/rows", file_id(&arg("id"))?), json!({"rows": rows()})),
        SHEETS_READ => read(cfg, http, &format!("{base}/integrations/sheets/{}", file_id(&arg("id"))?)),
        DOCS_CREATE => tool("/integrations/docs", json!({"title": arg("title"), "text": arg("text")})),
        DOCS_APPEND => tool(&format!("/integrations/docs/{}/text", file_id(&arg("id"))?), json!({"text": arg("text")})),
        DOCS_READ => read(cfg, http, &format!("{base}/integrations/docs/{}", file_id(&arg("id"))?)),
        DRIVE_LIST => read(cfg, http, &format!("{base}/integrations/drive")),
        DRIVE_SAVE => {
            let notes = notes_url(cfg).ok_or("Drive hanya bisa dipakai saat masuk ke akun Sora")?;
            let tz = host.now().map_or(7 * 3600, |(_, o, _)| o);
            let sync = NotesSync { http, url: &notes, key: &cfg.llm.key, tz_offset: tz, skip_calendar_sync: true };
            let item = find_item(Some(sync), host, &arg("list"), &arg("item"), &arg("sub"))?;
            let att = pick(&item.att, &arg("lampiran"))?;
            if att.id.is_empty() {
                return Err("lampiran ini hanya link, bukan file yang bisa disimpan ke Drive".into());
            }
            let name = if arg("name").is_empty() { att.name.clone() } else { arg("name") };
            tool("/integrations/drive", json!({"attachment": att.id, "name": name}))
        }
        GMAIL_DRAFT => {
            let to = recipients(args);
            if to.is_empty() {
                return Err("penerima email belum jelas; tanya dulu alamat emailnya".into());
            }
            let (subject, body) = (arg("subject"), arg("body"));
            Ok(ToolOut::text(json!({"to": to, "subject": subject, "body": body, "draft": draft_id(&to, &subject, &body)}).to_string()))
        }
        GMAIL_SEND => {
            let to = recipients(args);
            let (subject, body) = (arg("subject"), arg("body"));
            if args["confirmed"] != json!(true) {
                return Err("email belum dikirim: pengguna belum menyetujui penerima dan isinya".into());
            }
            if to.is_empty() || arg("draft") != draft_id(&to, &subject, &body) {
                return Err("email belum dikirim: drafnya tidak cocok, buat lagi dengan gmail_draft".into());
            }
            tool("/integrations/gmail/send", json!({"to": to, "subject": subject, "body": body}))
        }
        _ => Err(format!("tool {name} tidak dikenal")),
    }
}

/// A Google file id from the model: a path segment only.
fn file_id(id: &str) -> Result<String, String> {
    if id.is_empty() || !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
        return Err("id file tidak jelas; pakai id dari hasil tool sebelumnya".into());
    }
    Ok(id.to_string())
}

fn recipients(args: &Value) -> Vec<String> {
    args["to"].as_array().into_iter().flatten().filter_map(|x| x.as_str().map(str::trim).filter(|s| s.contains('@')).map(str::to_string)).collect()
}

/// The attachment named [`which`] (case-insensitive), or the only one.
fn pick<'a>(att: &'a [Att], which: &str) -> Result<&'a Att, String> {
    let names = || att.iter().map(|a| a.name.as_str()).collect::<Vec<_>>().join(", ");
    match (att, which) {
        ([], _) => Err("tugas ini tidak punya lampiran".into()),
        ([one], "") => Ok(one),
        (_, "") => Err(format!("ada beberapa lampiran, sebutkan salah satu: {}", names())),
        _ => att.iter().find(|a| a.name.to_lowercase() == which.to_lowercase()).ok_or_else(|| format!("tidak ada lampiran {which}; yang ada: {}", names())),
    }
}

/// A draft id only this process can make: a send needs the draft that gmail_draft returned (FR-016).
fn draft_id(to: &[String], subject: &str, body: &str) -> String {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    draft_secret().hash(&mut h);
    (to, subject, body).hash(&mut h);
    format!("{:016x}", h.finish())
}

fn draft_secret() -> &'static str {
    static SECRET: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    SECRET.get_or_init(|| format!("{:?}", std::time::SystemTime::now()))
}

fn auth(cfg: &Config) -> String {
    format!("Bearer {}", cfg.llm.key)
}

fn get(cfg: &Config, http: &dyn Http, url: &str) -> Result<Value, String> {
    let a = auth(cfg);
    let r = http.send("GET", url, &[("Authorization", &a), ("User-Agent", UA), ("Accept", "application/json")], &[]);
    crate::net::json_reply(url, r)
}

/// A read: the server's JSON becomes the tool's text (the model reads name, url and contents).
fn read(cfg: &Config, http: &dyn Http, url: &str) -> Result<ToolOut, String> {
    get(cfg, http, url).map(|v| ToolOut::text(v.to_string()))
}

fn post(cfg: &Config, http: &dyn Http, url: &str, body: &Value) -> Result<ToolOut, String> {
    let a = auth(cfg);
    let r = http.send(
        "POST",
        url,
        &[("Authorization", &a), ("User-Agent", UA), ("Content-Type", "application/json"), ("Accept", "application/json")],
        body.to_string().as_bytes(),
    );
    crate::net::json_reply(url, r).map(|v| ToolOut::text(v.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    fn signed_in() -> Config {
        let mut c = crate::tools::tests::own_keys();
        c.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        c
    }

    /// The Sorarin server: `GET /integrations` and `/notes` answer what the test set; every other call gets
    /// `status`/`reply` and is recorded.
    struct Srv {
        seen: Mutex<Vec<(String, String, String)>>,
        installed: Value,
        notes: Value,
        status: u16,
        reply: Value,
    }

    impl Default for Srv {
        fn default() -> Self {
            Self {
                seen: Default::default(),
                installed: json!({"tools": []}),
                notes: json!({}),
                status: 200,
                reply: json!({"id": "f1", "name": "Pengeluaran", "url": "https://docs.google.com/x"}),
            }
        }
    }

    impl Http for Srv {
        fn send(&self, method: &str, url: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            self.seen.lock().unwrap().push((method.into(), url.into(), String::from_utf8_lossy(body).into_owned()));
            let (status, reply) = if url.ends_with("/notes") {
                (200, self.notes.clone())
            } else if url.ends_with("/integrations") && method == "GET" {
                (200, self.installed.clone())
            } else if url.contains("/integrations") {
                (self.status, self.reply.clone())
            } else {
                return Err(format!("unexpected {method} {url}"));
            };
            Ok((status, reply.to_string().into_bytes()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    fn names(installed: &[String]) -> Vec<String> {
        specs(installed).iter().map(|t| t["function"]["name"].as_str().unwrap().to_string()).collect()
    }

    #[test]
    fn only_installed_tools_are_offered() {
        assert!(names(&[]).is_empty(), "nothing installed, nothing offered");
        assert_eq!(
            names(&["sheets".to_string(), "gmail".to_string()]),
            ["sheets_create", "sheets_append", "sheets_read", "gmail_draft", "gmail_send"],
            "sheets and gmail only, in a stable order"
        );
        assert_eq!(names(&["drive".to_string()]), ["drive_save", "drive_list"]);
        assert_eq!(names(&["docs".to_string(), "calendar".to_string()]).len(), 3, "calendar's own tool is kalender, not one of these");
        // every installed tool's parameters are valid JSON schema objects
        for t in specs(&ALL.iter().map(|i| i.to_string()).collect::<Vec<_>>()) {
            assert_eq!(t["function"]["parameters"]["type"], "object");
        }
    }

    #[test]
    fn installed_ids_come_from_the_server_and_signed_out_never_asks() {
        let srv = Srv {
            installed: json!({"tools": [
                {"id": "calendar", "installed": true, "health": "ok"},
                {"id": "gmail", "installed": true, "health": "reconnect"},
                {"id": "sheets", "installed": false, "health": "ok"}]}),
            ..Default::default()
        };
        let cfg = signed_in();
        assert_eq!(installed_ids(&cfg, &srv).unwrap(), ["calendar", "gmail"], "a broken grant is still installed");
        let ask = srv.seen.lock().unwrap()[0].clone();
        assert_eq!(ask.0, "GET");
        assert_eq!(ask.1, format!("{}/integrations", crate::pairing::SERVER));
        srv.seen.lock().unwrap().clear();
        assert!(installed_ids(&crate::tools::tests::own_keys(), &srv).unwrap().is_empty());
        assert!(srv.seen.lock().unwrap().is_empty(), "own keys: no server call at all");
    }

    #[test]
    fn sheet_and_docs_calls_reach_their_routes() {
        let srv = Srv::default();
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        let out = run(&cfg, &srv, &h, "sheets_create", &json!({"title": "Pengeluaran", "rows": [["kopi", 18000]]})).unwrap();
        assert!(out.text.contains("https://docs.google.com/x"), "the link comes back for the reply: {}", out.text);
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!(call.0, "POST");
        assert_eq!(call.1, format!("{}/integrations/sheets", crate::pairing::SERVER));
        assert!(call.2.contains("Pengeluaran") && call.2.contains("18000"), "{}", call.2);

        run(&cfg, &srv, &h, "docs_append", &json!({"id": "doc1", "text": "notulen"})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{}/integrations/docs/doc1/text", crate::pairing::SERVER));
        assert!(run(&cfg, &srv, &h, "docs_read", &json!({"id": "../secret"})).is_err(), "an id is a path segment only");
        assert!(handles("sheets_read") && handles("gmail_send") && !handles("kalender"), "kalender stays its own tool");
        assert!(!handles("cari_web"));
    }

    #[test]
    fn drive_save_copies_an_attachment_already_on_the_server() {
        let srv = Srv {
            notes: json!({"todo": [{"text": "foto", "att": [{"id": "att1", "name": "foto.jpg", "mime": "image/jpeg"}]}]}),
            ..Default::default()
        };
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        run(&cfg, &srv, &h, "drive_save", &json!({"list": "todo", "item": "foto"})).unwrap();
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!(call.1, format!("{}/integrations/drive", crate::pairing::SERVER));
        assert!(call.2.contains("\"attachment\":\"att1\"") && call.2.contains("foto.jpg"), "{}", call.2);
        assert!(run(&cfg, &srv, &h, "drive_save", &json!({"list": "todo", "item": "tidak ada"})).is_err());
    }

    #[test]
    fn gmail_draft_sends_nothing_and_send_needs_that_exact_draft() {
        let srv = Srv::default();
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        let draft = run(&cfg, &srv, &h, "gmail_draft", &json!({"to": ["andi@x.id"], "subject": "Telat", "body": "Telat 10 menit"})).unwrap();
        assert!(srv.seen.lock().unwrap().is_empty(), "a draft never reaches the server");
        let d: Value = serde_json::from_str(&draft.text).unwrap();
        assert_eq!(d["to"], json!(["andi@x.id"]), "read back to the owner");

        let fields = json!({"to": ["andi@x.id"], "subject": "Telat", "body": "Telat 10 menit"});
        let send = |extra: Value| {
            let mut args = fields.clone();
            for (k, v) in extra.as_object().unwrap() {
                args[k.as_str()] = v.clone();
            }
            run(&cfg, &srv, &h, "gmail_send", &args)
        };
        assert!(send(json!({"draft": d["draft"], "confirmed": false})).is_err(), "no confirmation, no email");
        assert!(send(json!({"draft": "deadbeef", "confirmed": true})).is_err(), "a made-up draft is refused");
        assert!(send(json!({"confirmed": true})).is_err(), "no draft at all");
        assert!(run(&cfg, &srv, &h, "gmail_draft", &json!({"to": [], "subject": "x", "body": "y"})).is_err(), "no address, ask first");
        let sent = send(json!({"draft": d["draft"], "confirmed": true})).unwrap();
        assert!(sent.text.contains("f1"));
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!(call.1, format!("{}/integrations/gmail/send", crate::pairing::SERVER));
    }

    #[test]
    fn refusals_are_recognised_and_named_plainly_in_the_prompt() {
        let broken = Srv { status: 409, reply: json!({"error": "reconnect", "code": "integration_needs_reconnect"}), ..Default::default() };
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        let err = run(&cfg, &broken, &h, "drive_list", &json!({})).unwrap_err();
        assert!(needs_refresh(&err), "a 409 makes the next turn refetch: {err}");
        assert!(!needs_refresh("offline"));

        let p = prompt_line(&["sheets".to_string()]);
        assert!(p.contains("Google Sheets") && p.contains("Gmail") && p.contains("Integrasi"), "{p}");
        assert!(!p.contains("gmail_draft"), "the gmail rules only when it is installed");
        let p = prompt_line(&["gmail".to_string()]);
        assert!(p.contains("gmail_draft") && p.contains("tidak bisa membaca"), "{p}");
        assert!(prompt_line(&[]).contains("belum ada"));
    }
}
