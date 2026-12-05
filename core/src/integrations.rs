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
pub const FORMS: &str = "forms";
/// Every tool, in the order the Integrasi page lists them.
pub const ALL: [&str; 6] = [CALENDAR, SHEETS, DOCS, DRIVE, GMAIL, FORMS];

const SHEETS_CREATE: &str = "sheets_create";
const SHEETS_APPEND: &str = "sheets_append";
const SHEETS_READ: &str = "sheets_read";
const SHEETS_OPEN: &str = "sheets_open";
const SHEETS_BATCH: &str = "sheets_batch";
const DOCS_CREATE: &str = "docs_create";
const DOCS_APPEND: &str = "docs_append";
const DOCS_READ: &str = "docs_read";
const DRIVE_SAVE: &str = "drive_save";
const DRIVE_LIST: &str = "drive_list";
const GMAIL_SEND: &str = "gmail_send";
const DRIVE_PICK: &str = "drive_pick";
const FORMS_CREATE: &str = "forms_create";
const FORMS_UPDATE: &str = "forms_update";
const FORMS_READ: &str = "forms_read";
const TOOLS: [&str; 15] = [
    SHEETS_CREATE, SHEETS_APPEND, SHEETS_READ, SHEETS_OPEN, SHEETS_BATCH, DOCS_CREATE, DOCS_APPEND, DOCS_READ, DRIVE_SAVE, DRIVE_LIST,
    GMAIL_SEND, DRIVE_PICK, FORMS_CREATE, FORMS_UPDATE, FORMS_READ,
];
/// Tools that change a file or send something: never offered directly, only as steps of a confirmed [`PLAN`].
const WRITES: [&str; 9] =
    [SHEETS_CREATE, SHEETS_APPEND, SHEETS_BATCH, DOCS_CREATE, DOCS_APPEND, DRIVE_SAVE, GMAIL_SEND, FORMS_CREATE, FORMS_UPDATE];
/// The integrations that work on Drive files: any one of them lets the user pick their own files for Sora.
const FILE_TOOLS: [&str; 4] = [DRIVE, DOCS, SHEETS, FORMS];
/// The tool the model calls to propose changes; they run only when the owner confirms (specs/012, FR-003).
pub const PLAN: &str = "rencana";
/// Calendar changes the account's `kalender` tool makes, which reach Google Calendar once Calendar is installed.
const CALENDAR_WRITES: [&str; 3] = ["add", "update", "delete"];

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
        FORMS => "Google Forms",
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

/// The integration a tool belongs to (`kalender` = Calendar).
pub fn tool_of(name: &str) -> Option<&'static str> {
    Some(match name {
        SHEETS_CREATE | SHEETS_APPEND | SHEETS_READ | SHEETS_OPEN | SHEETS_BATCH => SHEETS,
        DOCS_CREATE | DOCS_APPEND | DOCS_READ => DOCS,
        DRIVE_SAVE | DRIVE_LIST | DRIVE_PICK => DRIVE,
        GMAIL_SEND => GMAIL,
        FORMS_CREATE | FORMS_UPDATE | FORMS_READ => FORMS,
        "kalender" => CALENDAR,
        _ => return None,
    })
}

/// True when this call changes a file, sends, or (Calendar installed) changes the calendar: it needs a plan.
pub fn is_write(name: &str, args: &Value, installed: &[String]) -> bool {
    WRITES.contains(&name)
        || (name == "kalender"
            && installed.iter().any(|i| i == CALENDAR)
            && CALENDAR_WRITES.contains(&args["action"].as_str().unwrap_or("")))
}

/// Checks a proposed plan (data-model.md Plan): every call is a write of `tool` (a Google integration, or a
/// connected app's connector id), 1..=20 steps and calls. Returns the calls as (name, args).
pub fn check_plan(args: &Value, installed: &[String], connectors: &[crate::connectors::Tool]) -> Result<Vec<(String, Value)>, String> {
    let tool = args["tool"].as_str().unwrap_or("");
    let app = connectors.iter().any(|t| t.connector == tool && !t.read_only);
    if !app && !installed.iter().any(|i| i == tool) {
        return Err(format!("rencana ditolak: integrasi {tool:?} belum dipasang"));
    }
    let steps = args["steps"].as_array().map_or(0, Vec::len);
    if !(1..=20).contains(&steps) {
        return Err("rencana ditolak: tulis 1 sampai 20 langkah untuk pengguna".into());
    }
    let calls: Vec<(String, Value)> = args["calls"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|c| (c["name"].as_str().unwrap_or("").to_string(), if c["args"].is_object() { c["args"].clone() } else { json!({}) }))
        .collect();
    if !(1..=20).contains(&calls.len()) {
        return Err("rencana ditolak: isi 1 sampai 20 calls".into());
    }
    for (name, a) in &calls {
        let ok = if app {
            crate::connectors::find(connectors, name).is_some_and(|t| t.connector == tool && !t.read_only)
        } else {
            tool_of(name) == Some(tool) && is_write(name, a, installed)
        };
        if !ok {
            return Err(format!("rencana ditolak: {name} bukan perubahan {tool}; tool baca dipanggil langsung, bukan lewat rencana"));
        }
    }
    Ok(calls)
}

/// True when `name` is one of this module's tools (not the account's `kalender`).
pub fn handles(name: &str) -> bool {
    TOOLS.contains(&name)
}

/// True when the server refused a tool call because the tool is not installed (or needs reconnecting).
pub fn needs_refresh(err: &str) -> bool {
    err.contains("HTTP 409")
}

/// The model-facing specs of the installed tools, in a stable order; every connected app's changing tool goes
/// inside the same `rencana` (specs/029-mcp-connectors).
pub fn specs(installed: &[String], connectors: &[crate::connectors::Tool]) -> Vec<Value> {
    let on = |id: &str| installed.iter().any(|i| i.as_str() == id);
    let s = |d: &str| json!({"type": "string", "description": d});
    let f = |name: &str, desc: &str, params: Value| json!({"type": "function", "function": {"name": name, "description": desc, "parameters": params}});
    let mut v = vec![];
    // write tools are described inside `rencana`, never offered to call directly
    let mut writes: Vec<(&str, &str, Value)> = vec![];
    let app_writes = crate::connectors::writes(connectors);
    writes.extend(app_writes.iter().map(|(n, d, a)| (n.as_str(), d.as_str(), a.clone())));
    // the plan's `tool`: a Google id, or a connected app's id
    let mut plan_tools: Vec<&str> = ALL.to_vec();
    for t in connectors.iter().filter(|t| !t.read_only) {
        if !plan_tools.contains(&t.connector.as_str()) {
            plan_tools.push(&t.connector);
        }
    }
    if on(SHEETS) {
        v.push(f(SHEETS_OPEN, "Open a Google Spreadsheet the user gives as a link (or its id): returns id, name, url and its tabs. Sora remembers it, so later the user can name it.",
            json!({"type": "object", "properties": {"url": s("The spreadsheet link or id.")}, "required": ["url"]})));
        v.push(f(SHEETS_READ, "Read a spreadsheet tab (the id from sheets_open, sheets_create or drive_list): values, and the formula of cells that have one.",
            json!({"type": "object", "properties": {"id": s("The spreadsheet id."), "tab": s("The tab title (default: the first tab).")}, "required": ["id"]})));
        writes.push((SHEETS_CREATE, "create a spreadsheet in the Sora folder", json!({"title": "string", "rows": "[[cell, ...], ...]"})));
        writes.push((SHEETS_APPEND, "add rows at the end of a tab", json!({"id": "string", "rows": "[[cell, ...], ...]"})));
        writes.push((SHEETS_BATCH, "edit an existing spreadsheet, ops run in order; data from another spreadsheet goes in as ONE live reference in the top-left cell of the target range, =IMPORTRANGE(\"<url>\", \"'<Tab>'!<range>\"), never as copied values unless the owner asked for a copy; work on the owner's file directly, never on a copy", json!({"id": "string", "ops": [
            {"op": "duplicate_tab", "from": "tab title", "title": "new tab title"},
            {"op": "rename_tab", "tab": "tab title", "title": "new title"},
            {"op": "clear", "range": "'Tab'!A10:E40"},
            {"op": "write", "range": "'Tab'!A10", "values": "[[cell or =formula, ...], ...]"}]})));
    }
    if on(DOCS) {
        v.push(f(DOCS_READ, "Read the text of a document Sora created or the user picked (drive_pick).",
            json!({"type": "object", "properties": {"id": s("The document id.")}, "required": ["id"]})));
        writes.push((DOCS_CREATE, "create a Google Doc in the Sora folder", json!({"title": "string", "text": "string"})));
        writes.push((DOCS_APPEND, "append text to a document Sora created", json!({"id": "string", "text": "string"})));
    }
    if on(DRIVE) {
        v.push(f(DRIVE_LIST, "List the Drive files Sora can reach (ones it made and ones the user picked with drive_pick), most recently changed first; `name` finds files whose name contains it. To read a spreadsheet found here, sheets_open it with its id first. `drive: \"reconnect\"` in the result: the user must reconnect Drive in Integrasi.",
            json!({"type": "object", "properties": {"name": s("Part of the file name to look for (optional).")}})));
        writes.push((DRIVE_SAVE, "save a to-do attachment into Drive", json!({"list": "string", "item": "number or text", "sub": "optional", "lampiran": "optional attachment name", "name": "optional file name"})));
    }
    if FILE_TOOLS.iter().any(|t| on(t)) {
        v.push(f(DRIVE_PICK, "Get a link where the user picks their own Google Drive files (documents, spreadsheets, forms, anything) for Sora to read and edit, without a copy. Use it when the user wants Sora to work on a file Sora cannot reach; give them the link and wait until they say they picked it.",
            json!({"type": "object", "properties": {}})));
    }
    if on(FORMS) {
        v.push(f(FORMS_READ, "Read a Google Form Sora created or the user picked: its questions, the number of responses, a count of each chosen option and the written answers, and quiz scores. Use it for any question about the answers.",
            json!({"type": "object", "properties": {"id": s("The form id.")}, "required": ["id"]})));
        writes.push((FORMS_CREATE, "create a shareable Google Form (questionnaire, survey, sign-up, or a quiz with quiz: true) in the Sora folder; returns the link respondents open (url) and the edit link; type is short | paragraph | choice | checkbox | dropdown | scale | date; a quiz question gives its answer and points", json!({"title": "string", "description": "optional", "quiz": "bool", "items": [{"type": "choice", "title": "question", "options": ["a", "b"], "required": "bool", "answer": "quiz: the correct option(s)", "points": "quiz: number", "low": "scale: 0 or 1", "high": "scale: 2-10"}]})));
        writes.push((FORMS_UPDATE, "change a form, ops run in order; index counts questions from 0", json!({"id": "string", "ops": [
            {"op": "add", "index": "optional, default the end", "item": "a forms_create item"},
            {"op": "update", "index": 0, "item": "a forms_create item"},
            {"op": "delete", "index": 0},
            {"op": "move", "from": 0, "to": 2},
            {"op": "info", "title": "optional", "description": "optional"}]})));
    }
    if on(GMAIL) {
        writes.push((GMAIL_SEND, "send an email from the user's address", json!({"to": ["address"], "subject": "string", "body": "string"})));
    }
    if on(CALENDAR) {
        writes.push(("kalender", "add/update/delete an agenda event (synced to Google Calendar)", json!({"action": "add|update|delete", "...": "the kalender tool's own fields"})));
    }
    if !writes.is_empty() {
        let list: Vec<String> = writes.iter().map(|(n, d, a)| format!("- {n}: {d}; args {a}")).collect();
        let names: Vec<&str> = writes.iter().map(|w| w.0).collect();
        v.push(f(PLAN, &format!(
            "Propose a change to the user's files, an email, (Calendar) the agenda, or an app the user connected (tool = that app's id, e.g. \"linear\"). Nothing changes now: the user sees the steps and taps Konfirmasi or Batal, and only then the calls run, exactly once. Use it for EVERY change; reading needs no plan. After calling it, stop and wait for the answer. Work on the user's file directly: never make a copy of the file or of a tab unless the user asks (duplicate_tab only when the user wants a new tab from a template). Data from another spreadsheet is linked live with =IMPORTRANGE(\"<url>\", \"'<Tab>'!<range>\") in the top-left cell of the target range, not copied. Calls you can put in a plan:\n{}",
            list.join("\n")),
            json!({"type": "object", "properties": {
                "tool": {"type": "string", "enum": plan_tools, "description": "The integration (or connected app id) the change is for."},
                "kind": s("Short plain title in the user's language, e.g. \"Saran pengeditan pada spreadsheet\"."),
                "file": {"type": "object", "description": "The file the plan changes (absent for an email).", "properties": {"name": s("File name."), "url": s("File link.")}},
                "steps": {"type": "array", "items": {"type": "string"}, "description": "1-20 numbered lines in plain words saying exactly what will change (for an email: recipient, subject, and the text)."},
                "calls": {"type": "array", "description": "The exact calls that make those changes, in order.",
                    "items": {"type": "object", "properties": {"name": {"type": "string", "enum": names}, "args": {"type": "object"}}, "required": ["name", "args"]}}
            }, "required": ["tool", "kind", "steps", "calls"]})));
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
    if !installed.is_empty() {
        line.push_str(" Setiap perubahan file, email, atau (kalau Google Calendar terpasang) agenda harus lewat tool rencana; baca langsung tanpa rencana.");
    }
    if on(SHEETS) {
        line.push_str(" Angka apa pun tentang file harus dari sel yang kamu baca atau hasil rumus lembar; hitungan lain lewat tool hitung, jangan mengira-ngira. Data dari spreadsheet lain ditautkan langsung dengan =IMPORTRANGE(\"<url>\", \"'<Tab>'!<range>\") di sel kiri atas, bukan disalin, kecuali pengguna minta salinan; kerjakan file pengguna langsung, jangan membuat salinan file atau tab kecuali diminta.");
    }
    if FILE_TOOLS.iter().any(|t| on(t)) {
        line.push_str(" Kamu hanya bisa membuka file Drive yang kamu buat atau yang dipilih pengguna; untuk file lain milik pengguna, panggil drive_pick dan berikan link-nya supaya pengguna memilih file itu.");
    }
    if installed.iter().any(|i| i == GMAIL) {
        line.push_str(" Gmail hanya untuk mengirim email; kamu tidak bisa membaca, mencari atau meringkas email.");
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
        SHEETS_READ => {
            let tab = urlencoding(&arg("tab"));
            read(cfg, http, &format!("{base}/integrations/sheets/{}/grid?tab={tab}", file_id(&arg("id"))?))
        }
        SHEETS_OPEN => {
            let url = arg("url");
            if url.is_empty() {
                return Err("link spreadsheet-nya belum ada; minta pengguna menempelkan link-nya".into());
            }
            tool("/integrations/sheets/open", json!({"url": url}))
        }
        SHEETS_BATCH => {
            let ops = if args["ops"].is_array() { args["ops"].clone() } else { json!([]) };
            tool(&format!("/integrations/sheets/{}/batch", file_id(&arg("id"))?), json!({"ops": ops}))
        }
        DOCS_CREATE => tool("/integrations/docs", json!({"title": arg("title"), "text": arg("text")})),
        DOCS_APPEND => tool(&format!("/integrations/docs/{}/text", file_id(&arg("id"))?), json!({"text": arg("text")})),
        DOCS_READ => read(cfg, http, &format!("{base}/integrations/docs/{}", file_id(&arg("id"))?)),
        DRIVE_LIST => {
            let name = arg("name");
            let q = if name.is_empty() { String::new() } else { format!("?name={}", crate::net::encode(&name)) };
            read(cfg, http, &format!("{base}/integrations/drive{q}"))
        }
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
        DRIVE_PICK => tool("/integrations/picker", json!({})),
        FORMS_CREATE => {
            let items = if args["items"].is_array() { args["items"].clone() } else { json!([]) };
            tool("/integrations/forms", json!({"title": arg("title"), "description": arg("description"), "quiz": args["quiz"].as_bool().unwrap_or(false), "items": items}))
        }
        FORMS_UPDATE => {
            let ops = if args["ops"].is_array() { args["ops"].clone() } else { json!([]) };
            tool(&format!("/integrations/forms/{}/edit", file_id(&arg("id"))?), json!({"ops": ops}))
        }
        FORMS_READ => read(cfg, http, &format!("{base}/integrations/forms/{}", file_id(&arg("id"))?)),
        GMAIL_SEND => {
            let to = recipients(args);
            if to.is_empty() {
                return Err("email belum dikirim: penerimanya belum jelas".into());
            }
            tool("/integrations/gmail/send", json!({"to": to, "subject": arg("subject"), "body": arg("body")}))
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

/// A query value (a tab title may hold spaces and `&`).
fn urlencoding(v: &str) -> String {
    v.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => (b as char).to_string(),
            _ => format!("%{b:02X}"),
        })
        .collect()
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
        specs(installed, &[]).iter().map(|t| t["function"]["name"].as_str().unwrap().to_string()).collect()
    }

    #[test]
    fn only_installed_tools_are_offered() {
        assert!(names(&[]).is_empty(), "nothing installed, nothing offered");
        assert_eq!(
            names(&["sheets".to_string(), "gmail".to_string()]),
            ["sheets_open", "sheets_read", "drive_pick", "rencana"],
            "reads directly, every write only inside rencana, in a stable order"
        );
        assert_eq!(names(&["drive".to_string()]), ["drive_list", "drive_pick", "rencana"]);
        assert_eq!(names(&["forms".to_string()]), ["drive_pick", "forms_read", "rencana"]);
        assert_eq!(names(&["gmail".to_string()]), ["rencana"], "picking files needs a file integration");
        assert_eq!(names(&["docs".to_string(), "calendar".to_string()]), ["docs_read", "drive_pick", "rencana"], "calendar's own tool is kalender");
        let plan = specs(&["sheets".to_string(), "gmail".to_string()], &[]).pop().unwrap();
        let allowed = plan["function"]["parameters"]["properties"]["calls"]["items"]["properties"]["name"]["enum"].to_string();
        assert!(allowed.contains("sheets_batch") && allowed.contains("gmail_send") && !allowed.contains("sheets_read"), "{allowed}");
        // every installed tool's parameters are valid JSON schema objects
        for t in specs(&ALL.iter().map(|i| i.to_string()).collect::<Vec<_>>(), &[]) {
            assert_eq!(t["function"]["parameters"]["type"], "object");
        }
    }

    #[test]
    fn form_and_picker_calls_reach_their_routes_and_form_writes_need_a_plan() {
        let srv = Srv::default();
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        let base = crate::pairing::SERVER;
        run(&cfg, &srv, &h, "forms_create", &json!({"title": "Kepuasan", "quiz": false, "items": [{"type": "scale", "title": "Puas?"}]})).unwrap();
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!((call.0.as_str(), call.1.clone()), ("POST", format!("{base}/integrations/forms")));
        assert!(call.2.contains("Puas?"), "{}", call.2);
        run(&cfg, &srv, &h, "forms_update", &json!({"id": "f1", "ops": [{"op": "delete", "index": 0}]})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{base}/integrations/forms/f1/edit"));
        run(&cfg, &srv, &h, "forms_read", &json!({"id": "f1"})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{base}/integrations/forms/f1"));
        run(&cfg, &srv, &h, "drive_pick", &json!({})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{base}/integrations/picker"));
        let installed = vec!["forms".to_string()];
        assert!(is_write("forms_create", &json!({}), &installed) && !is_write("forms_read", &json!({}), &installed));
        let plan = json!({"tool": "forms", "kind": "Kuisioner", "steps": ["buat"], "calls": [{"name": "forms_create", "args": {}}]});
        assert!(check_plan(&plan, &installed, &[]).is_ok());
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

        run(&cfg, &srv, &h, "sheets_read", &json!({"id": "s1", "tab": "Desember 2026"})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{}/integrations/sheets/s1/grid?tab=Desember%202026", crate::pairing::SERVER));
        run(&cfg, &srv, &h, "sheets_open", &json!({"url": "https://docs.google.com/spreadsheets/d/abc/edit"})).unwrap();
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!(call.1, format!("{}/integrations/sheets/open", crate::pairing::SERVER));
        assert!(call.2.contains("spreadsheets/d/abc"), "{}", call.2);
        assert!(run(&cfg, &srv, &h, "sheets_open", &json!({})).is_err(), "no link, ask for it");
        run(&cfg, &srv, &h, "sheets_batch", &json!({"id": "s1", "ops": [{"op": "duplicate_tab", "from": "Nov", "title": "Des"}]})).unwrap();
        let call = srv.seen.lock().unwrap().last().cloned().unwrap();
        assert_eq!(call.1, format!("{}/integrations/sheets/s1/batch", crate::pairing::SERVER));
        assert!(call.2.contains("duplicate_tab"), "{}", call.2);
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
    fn plans_hold_only_installed_writes_of_their_own_tool() {
        let inst = vec!["sheets".to_string(), "gmail".to_string(), "calendar".to_string()];
        let plan = |tool: &str, calls: Value| json!({"tool": tool, "kind": "x", "steps": ["1. ubah"], "calls": calls});
        let ok = check_plan(&plan("sheets", json!([{"name": "sheets_batch", "args": {"id": "s1", "ops": []}}])), &inst, &[]).unwrap();
        assert_eq!(ok[0].0, "sheets_batch");
        assert!(check_plan(&plan("sheets", json!([{"name": "sheets_read", "args": {"id": "s1"}}])), &inst, &[]).is_err(), "a read is not a plan step");
        assert!(check_plan(&plan("sheets", json!([{"name": "gmail_send", "args": {}}])), &inst, &[]).is_err(), "another tool's write");
        assert!(check_plan(&plan("docs", json!([{"name": "docs_create", "args": {}}])), &inst, &[]).is_err(), "docs not installed");
        assert!(check_plan(&plan("sheets", json!([])), &inst, &[]).is_err(), "no calls");
        assert!(check_plan(&json!({"tool": "sheets", "steps": [], "calls": [{"name": "sheets_create", "args": {}}]}), &inst, &[]).is_err(), "no steps");
        let many: Vec<Value> = (0..21).map(|_| json!({"name": "sheets_append", "args": {}})).collect();
        assert!(check_plan(&plan("sheets", json!(many)), &inst, &[]).is_err(), "at most 20 calls");
        assert!(check_plan(&plan("calendar", json!([{"name": "kalender", "args": {"action": "add"}}])), &inst, &[]).is_ok());
        assert!(check_plan(&plan("calendar", json!([{"name": "kalender", "args": {"action": "list"}}])), &inst, &[]).is_err(), "listing is a read");
        assert!(is_write("kalender", &json!({"action": "delete"}), &inst));
        assert!(!is_write("kalender", &json!({"action": "add"}), &["sheets".to_string()]), "Agenda only: no plan needed");
        assert!(is_write("gmail_send", &json!({}), &[]) && !is_write("sheets_open", &json!({}), &inst));
    }

    fn app_tool(connector: &str, name: &str, read_only: bool) -> crate::connectors::Tool {
        crate::connectors::Tool {
            connector: connector.into(),
            connector_name: "Linear".into(),
            name: name.into(),
            description: "Buat issue".into(),
            input_schema: json!({"type": "object"}),
            read_only,
        }
    }

    #[test]
    fn a_connected_app_reads_directly_and_writes_only_through_the_plan() {
        let tools = vec![app_tool("linear", "list_issues", true), app_tool("linear", "create_issue", false)];
        let inst = vec!["sheets".to_string()];
        // the real list: tools.rs adds the connector reads next to the Google tools and the one rencana
        let cfg = signed_in();
        let host = crate::tools::tests::FakeHost::default();
        let all = crate::tools::specs(&cfg, &host, Some(inst.as_slice()), &tools);
        let all = all.as_array().unwrap();
        let names: Vec<&str> = all.iter().map(|t| t["function"]["name"].as_str().unwrap()).collect();
        assert!(names.contains(&"c_linear__list_issues") && !names.contains(&"c_linear__create_issue"), "reads direct, writes only in rencana: {names:?}");
        let plan = all.iter().find(|t| t["function"]["name"] == PLAN).expect("a connector write still offers rencana");
        let allowed = plan["function"]["parameters"]["properties"]["calls"]["items"]["properties"]["name"]["enum"].to_string();
        assert!(allowed.contains("c_linear__create_issue") && allowed.contains("sheets_create"), "one plan holds both: {allowed}");
        assert!(plan["function"]["parameters"]["properties"]["tool"]["enum"].to_string().contains("linear"));
        let plan = |calls: Value| json!({"tool": "linear", "kind": "Issue", "steps": ["1. buat issue"], "calls": calls});
        assert!(check_plan(&plan(json!([{"name": "c_linear__create_issue", "args": {"title": "x"}}])), &inst, &tools).is_ok());
        assert!(check_plan(&plan(json!([{"name": "c_linear__list_issues", "args": {}}])), &inst, &tools).is_err(), "a read is not a plan step");
        assert!(check_plan(&plan(json!([{"name": "sheets_create", "args": {}}])), &inst, &tools).is_err(), "another tool's write");
        assert!(check_plan(&plan(json!([{"name": "c_notion__create_page", "args": {}}])), &inst, &tools).is_err(), "an unknown app");
        assert!(check_plan(&plan(json!([{"name": "c_linear__create_issue", "args": {"title": "x"}}])), &inst, &[]).is_err(), "no app connected: refused");
    }

    #[test]
    fn drive_list_looks_a_name_up_in_the_whole_drive() {
        let srv = Srv::default();
        let h = crate::tools::tests::FakeHost::default();
        run(&signed_in(), &srv, &h, "drive_list", &json!({"name": "Laporan Kas Rina"})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{}/integrations/drive?name=Laporan+Kas+Rina", crate::pairing::SERVER));
        run(&signed_in(), &srv, &h, "drive_list", &json!({})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{}/integrations/drive", crate::pairing::SERVER));
    }

    #[test]
    fn gmail_send_needs_a_recipient() {
        let srv = Srv::default();
        let cfg = signed_in();
        let h = crate::tools::tests::FakeHost::default();
        assert!(run(&cfg, &srv, &h, "gmail_send", &json!({"to": [], "subject": "x", "body": "y"})).is_err());
        assert!(srv.seen.lock().unwrap().is_empty());
        run(&cfg, &srv, &h, "gmail_send", &json!({"to": ["andi@x.id"], "subject": "Telat", "body": "Telat 10 menit"})).unwrap();
        assert_eq!(srv.seen.lock().unwrap().last().unwrap().1, format!("{}/integrations/gmail/send", crate::pairing::SERVER));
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
        assert!(p.contains("IMPORTRANGE") && p.contains("hitung"), "live cross-file references and no mental arithmetic: {p}");
        assert!(!prompt_line(&["gmail".to_string()]).contains("IMPORTRANGE"), "the sheets rules only when Sheets is installed");
        assert!(p.contains("rencana") && !p.contains("tidak bisa membaca"), "the gmail rule only when it is installed: {p}");
        let p = prompt_line(&["gmail".to_string()]);
        assert!(p.contains("tidak bisa membaca"), "{p}");
        assert!(prompt_line(&[]).contains("belum ada"));
    }
}
