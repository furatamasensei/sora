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

/// The main to-do: tasks added without naming a list land here, and the app shows them at the top level (not as a
/// list card). Lists are made only when the user names one or asks to organize.
pub const INBOX: &str = "_inbox";
/// What the model is told the main to-do is called (it never sees `_inbox`); also accepted as `list`.
pub const MAIN: &str = "to-do utama";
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
    pub tz_offset: i32,
    pub skip_calendar_sync: bool,
}

impl NotesSync<'_> {
    fn send(&self, url: &str, method: &str, body: Option<&Value>) -> Result<(u16, Vec<u8>), String> {
        let auth = format!("Bearer {}", self.key);
        let tz = self.tz_offset.to_string();
        let mut h = vec![
            ("Authorization", auth.as_str()),
            ("User-Agent", crate::net::UA),
            ("Content-Type", "application/json"),
            ("Accept", "application/json"),
        ];
        if method == "PUT" && url == self.url {
            h.push(("X-Timezone-Offset", tz.as_str()));
            if self.skip_calendar_sync {
                h.push(("X-Skip-Calendar-Sync", "1"));
            }
        }
        let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
        self.http.send(method, url, &h, &body)
    }

    fn call(&self, method: &str, body: Option<&Value>) -> Result<Value, String> {
        crate::net::json_reply(self.url, self.send(self.url, method, body))
    }

    /// The account's settings next to `/notes` (tag colours `todo_tags`, the lists' own `todo_meta`), `{}` when it
    /// has none yet; None when this device may not read them (glasses) or the server is out of reach.
    fn settings(&self) -> Option<Map<String, Value>> {
        match self.send(&self.settings_url(), "GET", None) {
            Ok((200, b)) => serde_json::from_slice(&b).ok(),
            Ok((404, _)) => Some(Map::new()),
            _ => None,
        }
    }

    /// Replaces the settings keys in `update`; the others stay.
    fn put_settings(&self, update: Value) -> bool {
        matches!(self.send(&self.settings_url(), "PUT", Some(&update)), Ok((200..=299, _)))
    }

    fn settings_url(&self) -> String {
        format!("{}/settings", self.url.trim_end_matches("/notes"))
    }
}

pub fn spec() -> Value {
    let step = json!({"type": "object", "properties": {
        "text": {"type": "string", "description": "Short, clear title: a few words, verb first (\"Sewa truk\", \"Bayar listrik\"), at most 60 characters."},
        "desc": {"type": "string", "description": "Every detail behind the title: how, where, who, amounts, links, notes, what the user said about it."},
        "due": {"type": "string", "description": "Optional deadline, local ISO 8601 (2026-11-22 or 2026-11-22T09:00); any to-do with a due date or date+time appears in the Agenda and syncs automatically to Google Calendar."},
        "tags": {"type": "array", "items": {"type": "string"}, "description": "0-2 broad tags the user filters by (kerja, rumah, keuangan, penting)."}
    }, "required": ["text"]});
    let mut task = step.clone();
    task["properties"]["sub"] = json!({"type": "array", "items": step, "description": "Its subtasks: the steps of this task. One level only: a subtask has no subtasks."});
    json!({"type": "function", "function": {"name": "daftar",
        "description": "The user's to-do and checklists (shopping, to-do, packing… any name, any language), kept for \
            them and shared by all their devices. Use `daftar` (NOT `kalender`) whenever the user asks for a to-do, \
            task, checklist, shopping list, or multi-step plan — even if it has a date/time; never also call `kalender` \
            for the same item. (Use `kalender` instead for standalone meetings/appointments/events when no to-do is \
            requested.) Free-text notes are `catatan`, not this. Items show as text, \"[x] \" in front when done, \"(due …)\" after when \
            they have a deadline, \"📎 name (pdf|gambar|audio|link)\" for each attachment (read it with baca_lampiran), \" — …\" for its description; \
            a task with subtasks shows as {\"task\", \"sub\": [its subtasks]}. `show` before changing items by number. For \"put this on my shopping list\" about \
            something in view: look with the camera first, then add its name.\n\
            Making a to-do list or plan: build all of it in ONE `add` call with `items`, never item by item, then tell the user \
            briefly what you made. Titles are short and clear, like a checklist line; everything else (how, where, amounts, \
            options, the user's context) goes in `desc`, never in the title. Break a task into subtasks only when it takes \
            several separate steps the user would tick off one by one; a one-step task stays single, and a few steps that are \
            really one action are one task with the details in `desc`. Put each subtask under the task it is a step of (it \
            must serve that task's goal), in the order they would be done. Subtasks nest ONE level only (task → subtask): a \
            subtask cannot have its own subtasks, so when a step needs more detail write it in that subtask's `desc`, or make \
            the step a task of its own. Titles in one list (and subtasks in one task) are distinct. Use the list the user names; \
            a new plan without one gets a short list name after its goal. Adding steps to an existing task: `show`, then `add` \
            with `parent`.\n\
            Priority: put tasks in priority order, first what is most urgent or important (nearest deadline, what other tasks \
            wait on), unless the user gave their own order; subtasks in the order they are done. To re-prioritise a list (or a \
            task's subtasks) use ONE `reorder` call with the full new order.\n\
            Due dates: set `due` only when the user gives or clearly implies a deadline; never invent one. Work dates out from \
            the current date and time in your instructions (\"besok\" = tomorrow, a weekday name = its next coming day, \"lusa\" = \
            the day after tomorrow). Add a time only when the user says one (\"jam 9\", \"jam 4 sore\" = 16:00), in their local \
            24-hour time; a date alone means by the end of that day. Any to-do with a `due` (date or date+time) appears in the \
            Agenda and syncs automatically to Google Calendar. A subtask is due no later than its task. A reply's \
            `past_due` names items whose deadline has already passed: fix the date if you worked it out wrong.\n\
            Tags: 0-2 per task, broad themes the user would filter by (kerja, rumah, keuangan, kesehatan); a priority the user \
            names (penting, mendesak) is a tag too. Reuse the user's existing tags (`all_tags` when unsure) before making new \
            ones; a tag is one or two words, never the list's own name. New tags get a colour by themselves; `color_tag`, \
            `rename_tag` and `delete_tag` manage them across all lists.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "show", "update", "check", "uncheck", "remove", "reorder", "clear", "delete_list", "all_lists",
                "all_tags", "rename_tag", "delete_tag", "color_tag"],
                "description": "add items, show a list, update one item (text, desc, due and/or tags), check/uncheck it as done (a task's check covers its subtasks), remove it, reorder a list's tasks (or with `item` its subtasks), clear a list, delete a whole list, name all lists; all_tags names the tags with their colours and use, rename_tag/delete_tag/color_tag change one tag everywhere."},
            "list": {"type": "string", "description": "Leave it out for an ordinary task: it goes to the user's main to-do. Give a list name (as the user says it, in their language: 'belanja', 'shopping') ONLY when the user names a list or asks to organize/group tasks into one; never invent one such as 'to-do'. Not needed for all_lists."},
            "items": {"type": "array", "items": task, "description": "add: the new tasks, with their subtasks."},
            "parent": {"type": "string", "description": "add: put `items` under this existing task (its number from show or exact title) as its subtasks."},
            "item": {"type": "string", "description": "add: one short title (instead of `items`). Others: the task's number from show (1 = first) or its exact title."},
            "sub": {"type": "string", "description": "update/check/uncheck/remove: a subtask of `item`, by its number within that task (1 = first) or its exact title."},
            "new_text": {"type": "string", "description": "update: the new short title."},
            "desc": {"type": "string", "description": "add (with `item`)/update: the details behind the title. \"none\" removes it on update."},
            "due": {"type": "string", "description": "add (with `item`)/update: optional deadline, local ISO 8601 (2026-11-22 or 2026-11-22T09:00); any to-do with a due date or date+time appears in the Agenda and syncs automatically to Google Calendar. \"none\" removes it."},
            "tags": {"type": "array", "items": {"type": "string"}, "description": "add (with `item`)/update: the item's tags; on update the full new set ([] removes them all)."},
            "order": {"type": "array", "items": {"type": "integer"}, "description": "reorder: every current number from show, in the new order (e.g. [3, 1, 2])."},
            "tag": {"type": "string", "description": "rename_tag/delete_tag/color_tag: the tag."},
            "new_tag": {"type": "string", "description": "rename_tag: its new name (an existing tag's name merges the two)."},
            "color": {"type": "string", "enum": PALETTE.map(|(n, _)| n), "description": "color_tag: the new colour."}
        }, "required": ["action"]}}})
}

/// The longest title the app shows on one tidy line; details belong in `desc`.
const TITLE_MAX: usize = 60;

fn check_title(text: &str) -> Result<(), String> {
    match text.chars().count() {
        0 => Err("a task needs `text`".into()),
        n if n > TITLE_MAX => Err(format!(
            "title \"{text}\" is {n} characters; keep it short (at most {TITLE_MAX}, a few words) and put the details in `desc`"
        )),
        _ => Ok(()),
    }
}

fn check_due(due: &str) -> Result<(), String> {
    if !due.is_empty() && due != "none" && crate::time::parse_local(due).is_none() {
        return Err(format!("due \"{due}\" must be YYYY-MM-DD or YYYY-MM-DDTHH:MM"));
    }
    Ok(())
}

/// A title not yet among `siblings` (the app tells tasks apart by title).
fn check_new(siblings: &[Item], text: &str) -> Result<(), String> {
    match siblings.iter().any(|i| i.text.trim().to_lowercase() == text.to_lowercase()) {
        true => Err(format!("there is already a task \"{text}\" here; give it a distinct title")),
        false => Ok(()),
    }
}

/// The app's tag colours, by the names the model uses.
const PALETTE: [(&str, &str); 8] = [
    ("red", "#E57373"),
    ("orange", "#FFB74D"),
    ("yellow", "#FFD54F"),
    ("green", "#81C784"),
    ("cyan", "#4DD0E1"),
    ("blue", "#64B5F6"),
    ("purple", "#9575CD"),
    ("pink", "#F06292"),
];

/// A tag as one or two words fit a chip.
const TAG_MAX: usize = 24;

/// `tags` as given (an array of names), each under the spelling the account already uses for it.
fn tags_of(v: &Value, known: &[String]) -> Result<Vec<String>, String> {
    let mut out: Vec<String> = vec![];
    for t in v.as_array().into_iter().flatten().filter_map(Value::as_str) {
        let t = t.trim().trim_start_matches('#').trim();
        if t.is_empty() {
            continue;
        }
        if t.chars().count() > TAG_MAX {
            return Err(format!("tag \"{t}\" is too long; a tag is one or two words (at most {TAG_MAX} characters)"));
        }
        let t = known.iter().find(|k| k.to_lowercase() == t.to_lowercase()).cloned().unwrap_or_else(|| t.to_string());
        if !out.iter().any(|o| o.to_lowercase() == t.to_lowercase()) {
            out.push(t);
        }
    }
    Ok(out)
}

/// Every tag on the lists' items and subtasks, with how many carry it.
fn used_tags(lists: &Lists) -> Vec<(String, usize)> {
    let mut out: Vec<(String, usize)> = vec![];
    for name in lists.keys() {
        for it in items(lists, name) {
            for t in it.tags.iter().chain(it.sub.iter().flat_map(|c| &c.tags)) {
                match out.iter_mut().find(|(n, _)| n == t) {
                    Some((_, c)) => *c += 1,
                    None => out.push((t.clone(), 1)),
                }
            }
        }
    }
    out
}

/// Changes one tag on every item and subtask (`to` None removes it); the names of the lists that changed.
fn retag(lists: &mut Lists, tag: &str, to: Option<&str>) -> Vec<String> {
    let mut changed = vec![];
    let names: Vec<String> = lists.keys().cloned().collect();
    for name in names {
        let mut cur = items(lists, &name);
        let mut hit = false;
        for it in &mut cur {
            hit |= swap_tag(&mut it.tags, tag, to);
            for c in &mut it.sub {
                hit |= swap_tag(&mut c.tags, tag, to);
            }
        }
        if hit {
            lists.insert(name.clone(), to_json(&cur));
            changed.push(name);
        }
    }
    changed
}

/// Renames (or with `to` None removes) `tag` in one tag list, without doubling a name; whether it was there.
fn swap_tag(tags: &mut Vec<String>, tag: &str, to: Option<&str>) -> bool {
    let Some(i) = tags.iter().position(|t| t == tag) else { return false };
    tags.remove(i);
    if let Some(to) = to.filter(|to| !tags.iter().any(|t| t == to)) {
        tags.insert(i, to.to_string());
    }
    true
}

/// A step that falls due after the task it belongs to (a date alone runs to the end of that day).
fn due_after(step: &str, task: &str) -> bool {
    if step.len() < 10 || task.len() < 10 {
        return false;
    }
    step[..10] > task[..10] || (step.contains('T') && task.contains('T') && step > task)
}

fn check_step_due(task: &Item, step: &Item) -> Result<(), String> {
    match due_after(&step.due, &task.due) {
        true => Err(format!(
            "subtask \"{}\" is due {}, after its task \"{}\" ({}); a step must be done by its task's deadline",
            step.text, step.due, task.text, task.due
        )),
        false => Ok(()),
    }
}

/// One new item from the model, `{text, desc?, due?, tags?, sub?}`; `sub` only on a task, as the app nests one
/// level. `known` are the account's tags, whose spelling a new tag takes.
fn new_item(v: &Value, task: bool, known: &[String]) -> Result<Item, String> {
    let s = |k: &str| v[k].as_str().unwrap_or("").trim().to_string();
    let (text, due) = (s("text"), s("due"));
    check_title(&text)?;
    check_due(&due)?;
    let steps = v["sub"].as_array().map(Vec::as_slice).unwrap_or_default();
    if !task && !steps.is_empty() {
        return Err(format!("\"{text}\" is a subtask: subtasks nest one level only; put its steps in its `desc` or make it a task"));
    }
    let due = if due == "none" { String::new() } else { due };
    let mut it = Item { text, desc: s("desc"), due, tags: tags_of(&v["tags"], known)?, by: "sora".into(), ..Default::default() };
    for c in steps {
        let c = new_item(c, false, known)?;
        check_new(&it.sub, &c.text)?;
        check_step_due(&it, &c)?;
        it.sub.push(c);
    }
    Ok(it)
}

/// One list item. Stored as plain text when it is only text (what older builds read and write), else as
/// `{"text", "done", "due", "tags", "by"}`; `by` is absent for the account's owner and `"sora"` for tasks the
/// assistant added.
#[derive(Clone, Debug, PartialEq, Default)]
pub struct Item {
    pub text: String,
    pub done: bool,
    pub due: String,
    pub tags: Vec<String>,
    pub by: String,
    pub sub: Vec<Item>,
    /// Attachments the app added; kept as they are on every rewrite.
    pub att: Vec<Att>,
    /// The optional description written on the task's page.
    pub desc: String,
    /// Linked Google Calendar event id and canonical sync hash (managed by server).
    pub gcal_id: String,
    pub gcal_hash: String,
}

/// An item's attachment: a file on the Sorarin server (`id`, `mime`) or a link (`url`).
#[derive(Clone, Debug, PartialEq, Default)]
pub struct Att {
    pub id: String,
    pub url: String,
    pub name: String,
    pub mime: String,
}

impl Att {
    fn parse(v: &Value) -> Option<Att> {
        let s = |k: &str| v.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        let a = Att { id: s("id"), url: s("url"), name: s("name"), mime: s("mime") };
        (!a.id.is_empty() || !a.url.is_empty()).then_some(a)
    }

    fn to_value(&self) -> Value {
        if self.url.is_empty() {
            json!({"id": self.id, "name": self.name, "mime": self.mime})
        } else {
            json!({"url": self.url, "name": self.name})
        }
    }

    /// `pdf`, `gambar`, `audio` or `link`, as the model sees it.
    pub fn kind(&self) -> &'static str {
        match self.mime.as_str() {
            _ if !self.url.is_empty() => "link",
            "application/pdf" => "pdf",
            m if m.starts_with("image/") => "gambar",
            m if m.starts_with("audio/") => "audio",
            _ => "file",
        }
    }
}

impl Item {
    pub(crate) fn parse(v: &Value) -> Option<Item> {
        match v {
            Value::String(t) => Some(Item { text: t.clone(), ..Default::default() }),
            Value::Object(o) => Some(Item {
                text: o.get("text")?.as_str()?.to_string(),
                done: o.get("done").and_then(Value::as_bool).unwrap_or(false),
                due: o.get("due").and_then(Value::as_str).unwrap_or("").to_string(),
                tags: o
                    .get("tags")
                    .and_then(Value::as_array)
                    .map(|a| a.iter().filter_map(Value::as_str).map(str::to_string).collect())
                    .unwrap_or_default(),
                by: o.get("by").and_then(Value::as_str).unwrap_or("").to_string(),
                sub: o
                    .get("sub")
                    .and_then(Value::as_array)
                    .map(|a| a.iter().filter_map(Item::parse).collect())
                    .unwrap_or_default(),
                att: o.get("att").and_then(Value::as_array).map(|a| a.iter().filter_map(Att::parse).collect()).unwrap_or_default(),
                desc: o.get("desc").and_then(Value::as_str).unwrap_or("").to_string(),
                gcal_id: o.get("gcal_id").and_then(Value::as_str).unwrap_or("").to_string(),
                gcal_hash: o.get("gcal_hash").and_then(Value::as_str).unwrap_or("").to_string(),
            }),
            _ => None,
        }
    }

    fn to_value(&self) -> Value {
        if !self.done
            && self.due.is_empty()
            && self.tags.is_empty()
            && self.by.is_empty()
            && self.sub.is_empty()
            && self.att.is_empty()
            && self.desc.is_empty()
            && self.gcal_id.is_empty()
            && self.gcal_hash.is_empty()
        {
            return json!(self.text);
        }
        let mut o = json!({"text": self.text});
        if self.done {
            o["done"] = json!(true);
        }
        if !self.due.is_empty() {
            o["due"] = json!(self.due);
        }
        if !self.tags.is_empty() {
            o["tags"] = json!(self.tags);
        }
        if !self.by.is_empty() {
            o["by"] = json!(self.by);
        }
        if !self.sub.is_empty() {
            o["sub"] = json!(self.sub.iter().map(Item::to_value).collect::<Vec<_>>());
        }
        if !self.att.is_empty() {
            o["att"] = json!(self.att.iter().map(Att::to_value).collect::<Vec<_>>());
        }
        if !self.desc.is_empty() {
            o["desc"] = json!(self.desc);
        }
        if !self.gcal_id.is_empty() {
            o["gcal_id"] = json!(self.gcal_id);
        }
        if !self.gcal_hash.is_empty() {
            o["gcal_hash"] = json!(self.gcal_hash);
        }
        o
    }

    /// How the model sees it.
    fn shown(&self) -> String {
        let mut s = if self.done { format!("[x] {}", self.text) } else { self.text.clone() };
        for t in &self.tags {
            s += &format!(" #{t}");
        }
        if !self.due.is_empty() {
            s += &format!(" (due {})", self.due);
        }
        for a in &self.att {
            s += &format!(" 📎 {} ({})", a.name, a.kind());
        }
        if !self.desc.is_empty() {
            s += &format!(" — {}", self.desc);
        }
        s
    }
}

type Lists = Map<String, Value>;

fn items(lists: &Lists, name: &str) -> Vec<Item> {
    lists.get(name).and_then(Value::as_array).map(|a| a.iter().filter_map(Item::parse).collect()).unwrap_or_default()
}

fn to_json(items: &[Item]) -> Value {
    Value::Array(items.iter().map(Item::to_value).collect())
}

fn shown(items: &[Item]) -> Value {
    let one = |i: &Item| match i.sub.is_empty() {
        true => json!(i.shown()),
        false => json!({"task": i.shown(), "sub": i.sub.iter().map(Item::shown).collect::<Vec<_>>()}),
    };
    Value::Array(items.iter().map(one).collect())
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
fn find(list: &[Item], which: &str) -> Result<usize, String> {
    let w = which.trim();
    if let Ok(n) = w.parse::<usize>() {
        return (1..=list.len()).contains(&n).then(|| n - 1).ok_or_else(|| format!("no item {n}; the list has {}", list.len()));
    }
    list.iter()
        .position(|i| i.text.trim().to_lowercase() == w.to_lowercase())
        .ok_or_else(|| format!("no item \"{w}\" in the list; items: {}", shown(list)))
}

/// One item (or, with `sub`, one of its subtasks) from the up-to-date lists, for reading its attachments.
pub fn find_item(sync: Option<NotesSync>, host: &dyn Host, list: &str, item: &str, sub: &str) -> Result<Item, String> {
    let mut lists = load_lists(host)?;
    if let Some(s) = &sync {
        refresh(s, host, &mut lists)?;
    }
    let cur = items(&lists, &list.trim().to_lowercase());
    let it = cur.get(find(&cur, item)?).cloned().unwrap_or_default();
    if sub.trim().is_empty() {
        return Ok(it);
    }
    let i = find(&it.sub, sub)?;
    Ok(it.sub[i].clone())
}

/// Brings the local copy up to date: pending lists go up first, then the account's lists come down. Offline (or
/// with something still pending) the local copy is used as is.
fn refresh(sync: &NotesSync, host: &dyn Host, lists: &mut Lists) -> Result<(), String> {
    let mut pending = load_pending(host);
    if !pending.is_empty() {
        let up: Lists = pending.iter().map(|n| (n.clone(), to_json(&items(lists, n)))).collect();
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

/// Runs one `daftar` call (positional form, for tests); see [`run_args`].
pub fn run(sync: Option<NotesSync>, host: &dyn Host, action: &str, list: &str, item: &str, new_text: &str) -> Result<String, String> {
    run_args(sync, host, &json!({"action": action, "list": list, "item": item, "new_text": new_text}))
}

/// Saves `lists` on this device and sends the `names`d ones up; false when they stay pending (offline), to go
/// with the next call that reaches the server.
fn commit(sync: Option<&NotesSync>, host: &dyn Host, lists: &mut Lists, names: &[String]) -> Result<bool, String> {
    save(host, LOCAL, Value::Object(lists.clone()))?;
    let Some(s) = sync.filter(|_| !names.is_empty()) else { return Ok(true) };
    let up: Lists = names.iter().map(|n| (n.clone(), lists.get(n).cloned().unwrap_or(json!([])))).collect();
    match s.call("PUT", Some(&Value::Object(up))) {
        Ok(Value::Object(remote)) => {
            let mut changed = false;
            for n in names {
                if lists.contains_key(n) {
                    if let Some(v) = remote.get(n) {
                        lists.insert(n.clone(), v.clone());
                        changed = true;
                    }
                }
            }
            if changed {
                save(host, LOCAL, Value::Object(lists.clone()))?;
            }
            return Ok(true);
        }
        Ok(_) => return Ok(true),
        // kept on the device and retried later; the reason in the log (it was invisible: "synced": false only)
        Err(e) => host.event(crate::Event::Log(format!("daftar belum tersinkron: {e}"))),
    }
    let mut pending = load_pending(host);
    for n in names {
        if !pending.contains(n) {
            pending.push(n.clone());
        }
    }
    save(host, PENDING, json!(pending))?;
    Ok(false)
}

fn color_name(hex: &str) -> Option<&'static str> {
    PALETTE.iter().find(|(_, h)| h.eq_ignore_ascii_case(hex)).map(|(n, _)| *n)
}

/// Gives each tag on `cur` that has no colour yet the palette colour the account uses least; the new ones by name.
fn colour_new_tags(sync: &NotesSync, cur: &[Item]) -> Option<Map<String, Value>> {
    let tagged: Vec<&String> = cur.iter().flat_map(|i| i.tags.iter().chain(i.sub.iter().flat_map(|c| &c.tags))).collect();
    if tagged.is_empty() {
        return None;
    }
    let settings = sync.settings()?;
    let mut colors = settings.get("todo_tags").and_then(Value::as_object).cloned().unwrap_or_default();
    let mut new = Map::new();
    for t in tagged {
        if colors.keys().any(|k| k.to_lowercase() == t.to_lowercase()) {
            continue;
        }
        let uses = |hex: &str| colors.values().filter(|v| v.as_str().is_some_and(|c| c.eq_ignore_ascii_case(hex))).count();
        let (name, hex) = PALETTE.iter().min_by_key(|(_, hex)| uses(hex)).copied().unwrap_or(PALETTE[0]);
        colors.insert(t.clone(), json!(hex));
        new.insert(t.clone(), json!(name));
    }
    (!new.is_empty() && sync.put_settings(json!({ "todo_tags": colors }))).then_some(new)
}

/// `all_tags`, `rename_tag`, `delete_tag`, `color_tag`: one tag across every list, its colour and the lists' own tags.
fn tag_action(sync: Option<&NotesSync>, host: &dyn Host, lists: &mut Lists, action: &str, args: &Value) -> Result<String, String> {
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let mut settings = sync.and_then(NotesSync::settings);
    let mut colors = settings.as_ref().and_then(|m| m.get("todo_tags")).and_then(Value::as_object).cloned().unwrap_or_default();
    let used = used_tags(lists);
    if action == "all_tags" {
        let mut out = Map::new();
        for (n, c) in &used {
            out.insert(n.clone(), json!({"color": colors.get(n).and_then(Value::as_str).and_then(color_name), "tasks": c}));
        }
        for (n, v) in &colors {
            out.entry(n.clone()).or_insert_with(|| json!({"color": v.as_str().and_then(color_name), "tasks": 0}));
        }
        return Ok(json!({ "tags": out }).to_string());
    }
    if sync.is_some() && settings.is_none() {
        return Err("tag colours and names are managed from the phone app (or once back online); tagging tasks still works here".into());
    }
    let mut all: Vec<String> = used.into_iter().map(|(n, _)| n).collect();
    all.extend(colors.keys().filter(|k| !all.contains(k)).cloned().collect::<Vec<_>>());
    let want = arg("tag");
    let want = want.trim_start_matches('#').trim();
    let tag = all.iter().find(|t| t.to_lowercase() == want.to_lowercase()).cloned().ok_or(format!("no tag \"{want}\"; tags: {all:?}"))?;
    let (to, reply) = match action {
        "color_tag" => {
            let c = arg("color").to_lowercase();
            let names = PALETTE.map(|(n, _)| n);
            let (_, hex) = PALETTE.iter().find(|(n, _)| *n == c).ok_or(format!("color must be one of {}", names.join(", ")))?;
            colors.insert(tag.clone(), json!(hex));
            (None, json!({"tag": tag, "color": c}))
        }
        "rename_tag" => {
            let to = tags_of(&json!([arg("new_tag")]), &all)?.pop().ok_or("rename_tag needs `new_tag`")?;
            (Some(Some(to.clone())), json!({"renamed_tag": tag, "to": to}))
        }
        "delete_tag" => (Some(None), json!({ "deleted_tag": tag })),
        _ => return Err(format!("unknown action {action}")),
    };
    let mut reply = reply;
    // rename or delete: every item, the colours and the lists' own tags (`todo_meta`)
    if let Some(to) = &to {
        let changed = retag(lists, &tag, to.as_deref());
        if !commit(sync, host, lists, &changed)? {
            reply["synced"] = json!(false);
        }
        if let Some(hex) = colors.remove(&tag) {
            if let Some(to) = to {
                colors.entry(to.clone()).or_insert(hex);
            }
        }
        if let Some(Value::Object(meta)) = settings.as_mut().and_then(|m| m.get_mut("todo_meta")) {
            for m in meta.values_mut() {
                if let Some(tags) = m.get("tags").and_then(Value::as_array) {
                    let mut tags: Vec<String> = tags.iter().filter_map(Value::as_str).map(str::to_string).collect();
                    swap_tag(&mut tags, &tag, to.as_deref());
                    m["tags"] = json!(tags);
                }
            }
        }
    }
    if let (Some(s), Some(set)) = (sync, &settings) {
        let mut update = json!({ "todo_tags": colors });
        if let Some(meta) = set.get("todo_meta") {
            update["todo_meta"] = meta.clone();
        }
        if !s.put_settings(update) {
            reply["colors_saved"] = json!(false);
        }
    }
    Ok(reply.to_string())
}

/// Runs one `daftar` call; the reply is JSON for the model to put into the user's words.
pub fn run_args(sync: Option<NotesSync>, host: &dyn Host, args: &Value) -> Result<String, String> {
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let (action, item, sub, new_text, due, desc) = (arg("action"), arg("item"), arg("sub"), arg("new_text"), arg("due"), arg("desc"));
    check_due(&due)?;
    if !new_text.is_empty() {
        check_title(&new_text)?;
    }
    let mut lists = load_lists(host)?;
    if let Some(s) = &sync {
        refresh(s, host, &mut lists)?;
    }
    if action == "all_lists" {
        let names: Map<String, Value> = lists
            .iter()
            .filter(|(n, _)| n.as_str() != INBOX)
            .filter_map(|(n, v)| v.as_array().filter(|a| !a.is_empty()).map(|a| (n.clone(), json!(a.len()))))
            .collect();
        let main = lists.get(INBOX).and_then(Value::as_array).map_or(0, Vec::len);
        return Ok(json!({"lists": names, "main": main}).to_string());
    }
    if matches!(action.as_str(), "all_tags" | "rename_tag" | "delete_tag" | "color_tag") {
        return tag_action(sync.as_ref(), host, &mut lists, &action, args);
    }
    let name = match arg("list").to_lowercase() {
        n if n.is_empty() || n == MAIN || n == INBOX => INBOX.to_string(),
        n => n,
    };
    // what replies call it: the model never sees `_inbox`
    let label = if name == INBOX { MAIN } else { name.as_str() };
    let known: Vec<String> = used_tags(&lists).into_iter().map(|(n, _)| n).collect();
    let mut cur = items(&lists, &name);
    let edit = |field: &mut String, v: &str| match v {
        "" => {}
        "none" => field.clear(),
        v => *field = v.to_string(),
    };
    // the task `item` and, with `sub`, one of its subtasks
    let locate = |cur: &[Item]| -> Result<(usize, Option<usize>), String> {
        let i = find(cur, &item)?;
        Ok((i, if sub.is_empty() { None } else { Some(find(&cur[i].sub, &sub)?) }))
    };
    // deadlines this call set that have already passed: most likely a date worked out wrong
    let now = host.now().map(|(t, o, z)| crate::time::format(t, o, &z, "%Y-%m-%dT%H:%M"));
    let passed = |d: &str| now.as_deref().is_some_and(|n| d.len() >= 10 && if d.contains('T') { d < n } else { d < &n[..10] });
    let mut past: Vec<String> = vec![];
    let reply = match action.as_str() {
        "show" => return Ok(json!({"list": label, "items": shown(&cur)}).to_string()),
        "add" => {
            let new = match args["items"].as_array() {
                Some(a) if !a.is_empty() => a.clone(),
                _ if !item.is_empty() => vec![json!({"text": item, "desc": desc, "due": due, "tags": args["tags"]})],
                _ => return Err("add needs `items` or `item`".into()),
            };
            let parent = arg("parent");
            let p = if parent.is_empty() { None } else { Some(find(&cur, &parent)?) };
            let mut added = vec![];
            // a refused item returns before anything is saved: the call adds all of it or nothing
            for v in &new {
                let it = new_item(v, p.is_none(), &known)?;
                if let Some(p) = p {
                    check_step_due(&cur[p], &it)?;
                }
                past.extend(std::iter::once(&it).chain(&it.sub).filter(|i| passed(&i.due)).map(|i| i.text.clone()));
                let siblings = match p {
                    Some(p) => &mut cur[p].sub,
                    None => &mut cur,
                };
                check_new(siblings, &it.text)?;
                added.push(it.text.clone());
                siblings.push(it);
            }
            json!({"added": added, "list": label, "items": shown(&cur)})
        }
        "update" if !new_text.is_empty() || !due.is_empty() || !desc.is_empty() || args["tags"].is_array() => {
            let (i, j) = locate(&cur)?;
            let t = match j {
                Some(j) => &mut cur[i].sub[j],
                None => &mut cur[i],
            };
            let old = t.shown();
            if !new_text.is_empty() {
                t.text = new_text.clone();
            }
            edit(&mut t.due, &due);
            edit(&mut t.desc, &desc);
            if args["tags"].is_array() {
                t.tags = tags_of(&args["tags"], &known)?;
            }
            if !due.is_empty() && passed(&t.due) {
                past.push(t.text.clone());
            }
            let to = t.shown();
            let task = &cur[i];
            for c in task.sub.iter().enumerate().filter(|(k, _)| j.is_none_or(|j| j == *k)).map(|(_, c)| c) {
                check_step_due(task, c)?;
            }
            json!({"updated": old, "to": to, "list": label, "items": shown(&cur)})
        }
        a @ ("check" | "uncheck") => {
            let (i, j) = locate(&cur)?;
            let done = a == "check";
            let t = match j {
                Some(j) => &mut cur[i].sub[j],
                None => &mut cur[i],
            };
            t.done = done;
            if j.is_none() {
                // like the app: a task's tick covers its subtasks
                t.sub.iter_mut().for_each(|c| c.done = done);
            }
            let shown_item = t.shown();
            json!({"item": shown_item, "list": label, "items": shown(&cur)})
        }
        "remove" => {
            let gone = match locate(&cur)? {
                (i, Some(j)) => cur[i].sub.remove(j),
                (i, None) => cur.remove(i),
            };
            json!({"removed": gone.text, "list": label, "items": shown(&cur)})
        }
        "reorder" => {
            let order: Option<Vec<usize>> = args["order"]
                .as_array()
                .map(|a| a.iter().map(|v| v.as_u64().map(|n| n as usize).or_else(|| v.as_str()?.trim().parse().ok())).collect())
                .unwrap_or_default();
            let target = if item.is_empty() { &mut cur } else { &mut cur[find(&items(&lists, &name), &item)?].sub };
            let n = target.len();
            let mut sorted = order.clone().unwrap_or_default();
            sorted.sort_unstable();
            if sorted != (1..=n).collect::<Vec<_>>() {
                return Err(format!("`order` must name every item 1..={n} exactly once, in the new order"));
            }
            *target = order.unwrap_or_default().iter().map(|&k| target[k - 1].clone()).collect();
            json!({"reordered": name, "items": shown(&cur)})
        }
        "clear" => {
            cur.clear();
            json!({"cleared": name})
        }
        "delete_list" => {
            cur.clear();
            json!({"deleted_list": name})
        }
        "update" => return Err("update needs `item` and `new_text`, `desc`, `due` or `tags`".into()),
        _ => return Err(format!("unknown action {action}")),
    };
    let mut reply = reply;
    if !past.is_empty() {
        reply["past_due"] = json!(past);
    }
    // an empty list is a deleted one (the server keeps `name: []`, which no listing shows)
    if action == "delete_list" {
        lists.remove(&name);
    } else {
        lists.insert(name.clone(), to_json(&cur));
    }
    if !commit(sync.as_ref(), host, &mut lists, std::slice::from_ref(&name))? {
        reply["synced"] = json!(false);
    }
    if let Some(new) = sync.as_ref().filter(|_| matches!(action.as_str(), "add" | "update")).and_then(|s| colour_new_tags(s, &cur)) {
        reply["new_tags"] = Value::Object(new);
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
        assert_eq!(v(run("show", "", "", ""))["list"], json!(MAIN), "no list named: the main to-do");
        assert!(run("fly", "belanja", "", "").is_err());
    }

    /// Seen: "catet tugas ngajar jam 3" landed in a list "to-do" the user never asked for (a nested card in the app).
    #[test]
    fn a_task_without_a_named_list_goes_to_the_main_to_do() {
        let h = FakeHost::default();
        let run = |a: Value| run_args(None, &h, &a);
        let r = v(run(json!({"action": "add", "item": "Ngajar", "due": "2026-11-30T15:00"})));
        assert_eq!(r["list"], json!(MAIN), "told as the main to-do, never as `_inbox`");
        run(json!({"action": "add", "list": "belanja", "item": "susu"})).unwrap();
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(stored[INBOX], json!([{"text": "Ngajar", "due": "2026-11-30T15:00", "by": "sora"}]));
        // the name the replies use leads back to it
        run(json!({"action": "check", "list": MAIN, "item": "Ngajar"})).unwrap();
        assert_eq!(v(run(json!({"action": "show"})))["items"], json!(["[x] Ngajar (due 2026-11-30T15:00)"]));
        let all = v(run(json!({"action": "all_lists"})));
        assert_eq!(all, json!({"lists": {"belanja": 1}, "main": 1}), "the main to-do is not a list");
    }

    #[test]
    fn done_and_due() {
        let h = FakeHost::default();
        let run = |a: Value| run_args(None, &h, &a);
        run(json!({"action": "add", "list": "todo", "item": "bayar listrik", "due": "2026-11-25T09:00"})).unwrap();
        run(json!({"action": "add", "list": "todo", "item": "beli kado"})).unwrap();
        let r = v(run(json!({"action": "check", "list": "todo", "item": "2"})));
        assert_eq!(r["items"], json!(["bayar listrik (due 2026-11-25T09:00)", "[x] beli kado"]));
        // stored compactly: plain text stays plain (older builds read it), the rest as objects
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(
            stored["todo"],
            json!([
                {"text": "bayar listrik", "due": "2026-11-25T09:00", "by": "sora"},
                {"text": "beli kado", "done": true, "by": "sora"}
            ])
        );
        run(json!({"action": "uncheck", "list": "todo", "item": "beli kado"})).unwrap();
        run(json!({"action": "update", "list": "todo", "item": "1", "due": "none"})).unwrap();
        run(json!({"action": "update", "list": "todo", "item": "2", "due": "2026-11-24"})).unwrap();
        assert_eq!(v(run(json!({"action": "show", "list": "todo"})))["items"], json!(["bayar listrik", "beli kado (due 2026-11-24)"]));
        assert!(run(json!({"action": "add", "list": "todo", "item": "x", "due": "besok"})).unwrap_err().contains("YYYY-MM-DD"));
        assert!(run(json!({"action": "check", "list": "todo", "item": "9"})).is_err());
        assert!(run(json!({"action": "update", "list": "todo", "item": "1"})).is_err(), "nothing to change");
    }

    #[test]
    fn tags_survive_a_rewrite() {
        let v = json!({"text": "beli kopi", "done": true, "tags": ["kerja", "rumah"]});
        let item: Item = Item::parse(&v).unwrap();
        assert_eq!(item.tags, ["kerja", "rumah"]);
        assert_eq!(item.to_value(), v);
        assert!(item.shown().contains("#kerja"));
        // nothing but a text: still stored plainly, and an empty tag list is not written
        assert_eq!(Item::parse(&json!({"text": "x", "tags": []})).unwrap().to_value(), json!("x"));
        // an assistant update elsewhere in the list keeps a task's tags
        let h = FakeHost::default();
        h.store("daftar", r#"{"todo":[{"text":"a","tags":["kerja"]}]}"#).unwrap();
        run(None, &h, "add", "todo", "b", "").unwrap();
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(stored["todo"][0]["tags"], json!(["kerja"]));
    }

    #[test]
    fn subtasks_survive_a_rewrite() {
        let v = json!({"text": "proyek", "sub": [{"text": "bagian a", "done": true}, "bagian b"]});
        let item = Item::parse(&v).unwrap();
        assert_eq!(item.sub.len(), 2);
        assert_eq!(item.to_value(), v);
        // the assistant updating another item keeps the children
        let h = FakeHost::default();
        h.store("daftar", r#"{"todo":[{"text":"a","sub":["b"]},"c"]}"#).unwrap();
        run(None, &h, "update", "todo", "c", "d").unwrap();
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(stored["todo"][0]["sub"], json!(["b"]));
    }

    #[test]
    fn a_whole_plan_in_one_call() {
        let h = FakeHost::default();
        let r = v(run_args(None, &h, &json!({"action": "add", "list": "pindahan", "items": [
            {"text": "Sewa truk", "desc": "Engkel bak, Sabtu pagi, budget 800 rb", "due": "2026-11-28"},
            {"text": "Kemas barang", "sub": [
                {"text": "Beli kardus", "desc": "20 besar, 10 sedang"},
                {"text": "Kemas dapur", "due": "2026-11-27T19:00"}
            ]}
        ]})));
        assert_eq!(r["added"], json!(["Sewa truk", "Kemas barang"]));
        assert_eq!(
            r["items"],
            json!([
                "Sewa truk (due 2026-11-28) — Engkel bak, Sabtu pagi, budget 800 rb",
                {"task": "Kemas barang", "sub": ["Beli kardus — 20 besar, 10 sedang", "Kemas dapur (due 2026-11-27T19:00)"]}
            ])
        );
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(
            stored["pindahan"][1],
            json!({"text": "Kemas barang", "by": "sora", "sub": [
                {"text": "Beli kardus", "by": "sora", "desc": "20 besar, 10 sedang"},
                {"text": "Kemas dapur", "due": "2026-11-27T19:00", "by": "sora"}
            ]})
        );
        // steps for an existing task go under it with `parent`
        let r = v(run_args(None, &h, &json!({"action": "add", "list": "pindahan", "parent": "2", "items": [{"text": "Kemas kamar"}]})));
        assert_eq!(r["items"][1]["sub"][2], json!("Kemas kamar"));
        assert!(run_args(None, &h, &json!({"action": "add", "list": "pindahan", "parent": "9", "item": "x"})).is_err());
    }

    #[test]
    fn subtasks_nest_one_level_only() {
        let h = FakeHost::default();
        let deep = json!({"action": "add", "list": "todo", "items": [{"text": "a", "sub": [{"text": "b", "sub": [{"text": "c"}]}]}]});
        assert!(run_args(None, &h, &deep).unwrap_err().contains("one level"));
        run(None, &h, "add", "todo", "a", "").unwrap();
        let under = json!({"action": "add", "list": "todo", "parent": "a", "items": [{"text": "b", "sub": [{"text": "c"}]}]});
        assert!(run_args(None, &h, &under).unwrap_err().contains("one level"));
        assert_eq!(v(run(None, &h, "show", "todo", "", ""))["items"], json!(["a"]), "a refused call changes nothing");
    }

    #[test]
    fn titles_stay_short_and_unique() {
        let h = FakeHost::default();
        let long = "Telepon tukang AC untuk servis rutin dan tanyakan juga soal freon yang bocor";
        let e = run(None, &h, "add", "todo", long, "").unwrap_err();
        assert!(e.contains("desc"), "{e}");
        let e = run_args(None, &h, &json!({"action": "add", "list": "todo", "items": [{"text": "a", "sub": [{"text": long}]}]})).unwrap_err();
        assert!(e.contains("desc"), "{e}");
        run(None, &h, "add", "todo", "Servis AC", "").unwrap();
        assert!(run(None, &h, "update", "todo", "1", long).unwrap_err().contains("desc"));
        // the app tells tasks apart by their title
        assert!(run(None, &h, "add", "todo", "servis ac", "").unwrap_err().contains("already"));
        assert!(run_args(None, &h, &json!({"action": "add", "list": "x", "items": [{"text": "b"}, {"text": "b"}]})).is_err());
    }

    #[test]
    fn subtasks_are_changed_through_their_task() {
        let h = FakeHost::default();
        let run = |a: Value| run_args(None, &h, &a);
        run(json!({"action": "add", "list": "todo", "items": [{"text": "Pajak", "sub": [{"text": "Unduh bukti potong"}, {"text": "Isi SPT"}]}]})).unwrap();
        run(json!({"action": "update", "list": "todo", "item": "1", "sub": "2", "desc": "lewat DJP Online"})).unwrap();
        let r = v(run(json!({"action": "check", "list": "todo", "item": "pajak", "sub": "unduh bukti potong"})));
        assert_eq!(r["items"], json!([{"task": "Pajak", "sub": ["[x] Unduh bukti potong", "Isi SPT — lewat DJP Online"]}]));
        // like the app: a task's tick covers its subtasks
        let r = v(run(json!({"action": "check", "list": "todo", "item": "1"})));
        assert_eq!(r["items"], json!([{"task": "[x] Pajak", "sub": ["[x] Unduh bukti potong", "[x] Isi SPT — lewat DJP Online"]}]));
        run(json!({"action": "update", "list": "todo", "item": "1", "sub": "2", "desc": "none"})).unwrap();
        let r = v(run(json!({"action": "remove", "list": "todo", "item": "1", "sub": "1"})));
        assert_eq!(r["items"], json!([{"task": "[x] Pajak", "sub": ["[x] Isi SPT"]}]));
        assert!(run(json!({"action": "check", "list": "todo", "item": "1", "sub": "5"})).is_err());
    }

    #[test]
    fn tags_on_tasks_reuse_the_users_spelling() {
        let h = FakeHost::default();
        h.store("daftar", r##"{"rumah":[{"text":"Cuci mobil","tags":["Rumah"]}]}"##).unwrap();
        let r = v(run_args(None, &h, &json!({"action": "add", "list": "todo", "items": [
            {"text": "Kirim laporan", "tags": ["#kerja", "penting"], "sub": [{"text": "Cek angka", "tags": ["kerja"]}]},
            {"text": "Sapu teras", "tags": ["rumah"]}
        ]})));
        assert_eq!(r["items"], json!([{"task": "Kirim laporan #kerja #penting", "sub": ["Cek angka #kerja"]}, "Sapu teras #Rumah"]));
        run_args(None, &h, &json!({"action": "update", "list": "todo", "item": "1", "tags": ["kerja"]})).unwrap();
        let r = v(run_args(None, &h, &json!({"action": "update", "list": "todo", "item": "2", "tags": []})));
        assert_eq!(r["items"], json!([{"task": "Kirim laporan #kerja", "sub": ["Cek angka #kerja"]}, "Sapu teras"]));
        let e = run_args(None, &h, &json!({"action": "add", "list": "todo", "items": [{"text": "x", "tags": ["urusan rumah tangga yang panjang sekali"]}]}));
        assert!(e.unwrap_err().contains("tag"));
    }

    #[test]
    fn reorder_by_priority_in_one_call() {
        let h = FakeHost::default();
        let run = |a: Value| run_args(None, &h, &a);
        run(json!({"action": "add", "list": "todo", "items": [{"text": "a"}, {"text": "b", "sub": [{"text": "b1"}, {"text": "b2"}]}, {"text": "c"}]})).unwrap();
        let r = v(run(json!({"action": "reorder", "list": "todo", "order": [3, 1, 2]})));
        assert_eq!(r["items"], json!(["c", "a", {"task": "b", "sub": ["b1", "b2"]}]));
        let r = v(run(json!({"action": "reorder", "list": "todo", "item": "b", "order": ["2", "1"]})));
        assert_eq!(r["items"][2]["sub"], json!(["b2", "b1"]));
        assert!(run(json!({"action": "reorder", "list": "todo", "order": [1, 2]})).unwrap_err().contains("every"));
        assert!(run(json!({"action": "reorder", "list": "todo", "order": [1, 1, 2]})).is_err());
    }

    #[test]
    fn a_step_is_due_by_its_task() {
        let h = FakeHost::default();
        let late = json!({"action": "add", "list": "todo", "items": [{"text": "Pindahan", "due": "2026-11-28", "sub": [{"text": "Sewa truk", "due": "2026-11-29"}]}]});
        assert!(run_args(None, &h, &late).unwrap_err().contains("after its task"));
        // the same day is fine: a date alone runs to the end of that day
        let ok = json!({"action": "add", "list": "todo", "items": [{"text": "Pindahan", "due": "2026-11-28", "sub": [{"text": "Sewa truk", "due": "2026-11-28T08:00"}]}]});
        run_args(None, &h, &ok).unwrap();
        assert!(run_args(None, &h, &json!({"action": "update", "list": "todo", "item": "1", "sub": "1", "due": "2026-11-30"})).is_err());
        assert!(run_args(None, &h, &json!({"action": "update", "list": "todo", "item": "1", "due": "2026-11-27"})).is_err(), "nor by moving the task");
        let e = run_args(None, &h, &json!({"action": "add", "list": "todo", "parent": "1", "items": [{"text": "Kemas", "due": "2026-12-01"}]}));
        assert!(e.unwrap_err().contains("after its task"));
    }

    #[test]
    fn a_due_in_the_past_is_flagged() {
        let h = FakeHost::default(); // its clock: see FakeHost::now
        let now = h.now().map(|(t, o, z)| crate::time::format(t, o, &z, "%Y-%m-%d")).unwrap();
        let r = v(run_args(None, &h, &json!({"action": "add", "list": "todo", "items": [{"text": "a", "due": "2020-01-01"}, {"text": "b", "due": now}]})));
        assert_eq!(r["past_due"], json!(["a"]));
    }

    /// `/notes` and `/settings` of one account, merged per key like the Sorarin server; `glasses` gets 401 on settings.
    #[derive(Default)]
    struct Account {
        notes: Mutex<Lists>,
        settings: Mutex<Lists>,
        glasses: bool,
    }

    impl Http for Account {
        fn send(&self, method: &str, url: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            let store = match url {
                "https://srv/notes" => &self.notes,
                "https://srv/settings" if self.glasses => return Ok((401, b"{}".to_vec())),
                "https://srv/settings" => &self.settings,
                _ => panic!("{url}"),
            };
            let mut n = store.lock().unwrap();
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
    fn sora_manages_the_accounts_tags() {
        let srv = Account::default();
        srv.settings.lock().unwrap().insert("todo_tags".into(), json!({"kerja": "#E57373"}));
        srv.settings.lock().unwrap().insert("todo_meta".into(), json!({"proyek": {"tags": ["kerja", "lama"]}}));
        srv.settings.lock().unwrap().insert("voiceprint".into(), json!("VP"));
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 7 * 3600, skip_calendar_sync: false });
        let h = FakeHost::default();
        let run = |a: Value| v(run_args(s, &h, &a));
        // a new tag gets a palette colour the account does not use yet
        let r = run(json!({"action": "add", "list": "todo", "items": [{"text": "Rapat", "tags": ["kerja"]}, {"text": "Bayar PBB", "tags": ["keuangan"]}]}));
        assert_eq!(r["new_tags"], json!({"keuangan": "orange"}));
        assert_eq!(srv.settings.lock().unwrap()["todo_tags"], json!({"kerja": "#E57373", "keuangan": "#FFB74D"}));
        assert_eq!(
            run(json!({"action": "all_tags"}))["tags"],
            json!({"kerja": {"color": "red", "tasks": 1}, "keuangan": {"color": "orange", "tasks": 1}})
        );
        run(json!({"action": "color_tag", "tag": "Keuangan", "color": "green"}));
        assert_eq!(srv.settings.lock().unwrap()["todo_tags"]["keuangan"], json!("#81C784"));
        assert!(run_args(s, &h, &json!({"action": "color_tag", "tag": "keuangan", "color": "brown"})).unwrap_err().contains("red"));
        // renaming reaches every list, the colours and the lists' own tags
        run(json!({"action": "rename_tag", "tag": "kerja", "new_tag": "kantor"}));
        assert_eq!(srv.notes.lock().unwrap()["todo"][0]["tags"], json!(["kantor"]));
        assert_eq!(srv.settings.lock().unwrap()["todo_tags"], json!({"kantor": "#E57373", "keuangan": "#81C784"}));
        assert_eq!(srv.settings.lock().unwrap()["todo_meta"]["proyek"]["tags"], json!(["kantor", "lama"]));
        run(json!({"action": "delete_tag", "tag": "kantor"}));
        assert_eq!(srv.notes.lock().unwrap()["todo"][0], json!({"text": "Rapat", "by": "sora"}));
        assert_eq!(srv.settings.lock().unwrap()["todo_tags"], json!({"keuangan": "#81C784"}));
        assert_eq!(srv.settings.lock().unwrap()["todo_meta"]["proyek"]["tags"], json!(["lama"]));
        assert_eq!(srv.settings.lock().unwrap()["voiceprint"], json!("VP"), "other settings stay");
        assert!(run_args(s, &h, &json!({"action": "delete_tag", "tag": "nope"})).is_err());
    }

    #[test]
    fn glasses_tag_tasks_but_leave_colours_to_the_phone() {
        let srv = Account { glasses: true, ..Default::default() };
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 7 * 3600, skip_calendar_sync: false });
        let h = FakeHost::default();
        let r = v(run_args(s, &h, &json!({"action": "add", "list": "todo", "items": [{"text": "Rapat", "tags": ["kerja"]}]})));
        assert_eq!(srv.notes.lock().unwrap()["todo"][0]["tags"], json!(["kerja"]));
        assert!(r.get("new_tags").is_none());
        assert!(run_args(s, &h, &json!({"action": "color_tag", "tag": "kerja", "color": "blue"})).unwrap_err().contains("phone"));
    }

    #[test]
    fn att_survives_a_rewrite() {
        let att = json!([{"id": "a1", "name": "struk.jpg", "mime": "image/jpeg"}, {"url": "https://x.id/a", "name": "artikel"}]);
        let h = FakeHost::default();
        h.store("daftar", &json!({"todo": [{"text": "bayar", "att": att}, "c"]}).to_string()).unwrap();
        run(None, &h, "check", "todo", "bayar", "").unwrap();
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(stored["todo"][0]["att"], att);
        assert_eq!(stored["todo"][0]["done"], json!(true));
    }

    #[test]
    fn desc_survives_a_rewrite_and_shows() {
        let h = FakeHost::default();
        h.store("daftar", &json!({"todo": [{"text": "bayar", "desc": "pakai rekening BCA"}]}).to_string()).unwrap();
        run(None, &h, "check", "todo", "bayar", "").unwrap();
        let stored: Value = serde_json::from_str(&h.kv.lock().unwrap()["daftar"]).unwrap();
        assert_eq!(stored["todo"][0]["desc"], json!("pakai rekening BCA"));
        assert_eq!(v(run(None, &h, "show", "todo", "", ""))["items"], json!(["[x] bayar — pakai rekening BCA"]));
    }

    #[test]
    fn listing_shows_attachments() {
        let h = FakeHost::default();
        let att = json!([{"id": "a1", "name": "struk.jpg", "mime": "image/jpeg"}, {"url": "https://x.id/a", "name": "artikel"},
            {"id": "a2", "name": "kontrak", "mime": "application/pdf"}, {"id": "a3", "name": "rekaman", "mime": "audio/mp4"}]);
        h.store("daftar", &json!({"todo": [{"text": "bayar", "att": att}]}).to_string()).unwrap();
        assert_eq!(
            v(run(None, &h, "show", "todo", "", ""))["items"],
            json!(["bayar 📎 struk.jpg (gambar) 📎 artikel (link) 📎 kontrak (pdf) 📎 rekaman (audio)"])
        );
    }

    #[test]
    fn lists_from_older_builds_are_kept_and_synced() {
        let srv = NotesServer::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 7 * 3600, skip_calendar_sync: false });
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
            assert!(headers.contains(&("Accept", "application/json")));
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
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 7 * 3600, skip_calendar_sync: false });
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
        assert_eq!(
            srv.notes.lock().unwrap()["belanja"],
            json!([
                {"text": "susu", "by": "sora"},
                {"text": "telur ayam", "by": "sora"}
            ])
        );
    }

    #[test]
    fn offline_changes_are_kept_and_sent_later() {
        let srv = NotesServer::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 7 * 3600, skip_calendar_sync: false });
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

    #[test]
    fn gcal_fields_survive_rewrite_and_block_compaction() {
        let v = json!({
            "text": "Bayar listrik",
            "due": "2026-12-03T09:00",
            "gcal_id": "td_123",
            "gcal_hash": "9f8e7d6c5b4a3210",
            "sub": [{"text": "Cek tagihan", "gcal_id": "td_sub", "gcal_hash": "abcdef0123456789"}]
        });
        let item = Item::parse(&v).unwrap();
        assert_eq!(item.gcal_id, "td_123");
        assert_eq!(item.gcal_hash, "9f8e7d6c5b4a3210");
        assert_eq!(item.sub[0].gcal_id, "td_sub");
        assert_eq!(item.to_value(), v);

        // Plain-string compaction requires gcal_id and gcal_hash to both be empty.
        let only_gcal = Item { text: "x".into(), gcal_id: "g1".into(), ..Default::default() };
        assert_eq!(only_gcal.to_value(), json!({"text": "x", "gcal_id": "g1"}));
        assert_eq!(Item::parse(&json!({"text": "x", "gcal_id": "", "gcal_hash": ""})).unwrap().to_value(), json!("x"));
    }

    #[test]
    fn notes_sync_sends_tz_and_skip_calendar_headers_on_put() {
        type CapturedReq = (String, String, Vec<(String, String)>);
        #[derive(Default)]
        struct Cap(Mutex<Vec<CapturedReq>>);
        impl Http for Cap {
            fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], _: &[u8]) -> Result<(u16, Vec<u8>), String> {
                self.0.lock().unwrap().push((
                    method.into(),
                    url.into(),
                    headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
                ));
                Ok((200, b"{}".to_vec()))
            }
            fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
                unreachable!()
            }
        }
        let srv = Cap::default();
        let h = FakeHost::default();
        let s = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: -18000, skip_calendar_sync: true });
        run_args(s, &h, &json!({"action": "add", "list": "todo", "item": "x", "due": "2026-12-03T09:00"})).unwrap();
        let calls = srv.0.lock().unwrap().clone();
        let put = calls.iter().find(|(m, u, _)| m == "PUT" && u == "https://srv/notes").unwrap();
        assert!(put.2.contains(&("X-Timezone-Offset".into(), "-18000".into())));
        assert!(put.2.contains(&("X-Skip-Calendar-Sync".into(), "1".into())));

        srv.0.lock().unwrap().clear();
        let s2 = Some(NotesSync { http: &srv, url: "https://srv/notes", key: "tok", tz_offset: 25200, skip_calendar_sync: false });
        run_args(s2, &h, &json!({"action": "add", "list": "todo", "item": "y"})).unwrap();
        let calls = srv.0.lock().unwrap().clone();
        let put = calls.iter().find(|(m, u, _)| m == "PUT" && u == "https://srv/notes").unwrap();
        assert!(put.2.contains(&("X-Timezone-Offset".into(), "25200".into())));
        assert!(!put.2.iter().any(|(k, _)| k == "X-Skip-Calendar-Sync"));
    }
}
