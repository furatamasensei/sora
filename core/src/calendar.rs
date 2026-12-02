//! The account's built-in Agenda (`kalender`) and dated to-dos, through the Sorarin server's `/agenda` and `/notes`,
//! so the phone, computers and glasses all see and change the same schedule—even offline or before Google Calendar is
//! connected. When Google Calendar is connected, the server auto-syncs changes in the background.
use crate::config::Config;
use crate::lists::{notes_url, Item, INBOX, MAIN};
use crate::{Host, Http};
use serde_json::{json, Map, Value};
use std::sync::atomic::{AtomicU64, Ordering};

static NEXT_ID_SEQ: AtomicU64 = AtomicU64::new(0);

/// The Agenda endpoint, when this device talks to the Sorarin server (like [`crate::lists::notes_url`]).
pub fn agenda_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/agenda", crate::pairing::SERVER))
}

/// Alias kept for callers gating the `kalender` tool.
pub fn calendar_url(cfg: &Config) -> Option<String> {
    agenda_url(cfg)
}

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    json!({"type": "function", "function": {"name": "kalender",
        "description": "The user's built-in Agenda on every device (works even offline or without Google Calendar, \
            and auto-syncs with Google Calendar when connected). Use `kalender` (NOT `daftar`) for scheduled events, \
            meetings, appointments, or time reminders when the user did NOT ask for a to-do/checklist; never call \
            both `kalender` and `daftar` for the same item. list returns both Agenda events (`source:\"agenda\"`) and \
            dated to-dos (`source:\"todo\"`) in a time range; add creates an event; update or delete an Agenda event \
            by its id from list (items with `source:\"todo\"` must be updated/checked/removed via `daftar`, never this); \
            remind = an event that notifies the user at a time (for \"remind me to …\", also \"in 10 minutes\": compute \
            from the current time). Times are local, ISO 8601 like 2026-11-21T15:30 (a date alone = all day).",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["list", "add", "update", "delete", "remind"]},
            "from": s("list: range start (YYYY-MM-DD or YYYY-MM-DDTHH:MM)."),
            "to": s("list: range end (YYYY-MM-DD or YYYY-MM-DDTHH:MM)."),
            "id": s("update/delete: the agenda event id from list."),
            "title": s("add/remind/update: the event's title, in the user's words."),
            "start": s("add/update: start; remind: when to notify."),
            "end": s("add/update: end (default: one hour after start, or next day for all-day)."),
            "location": s("add/update: optional place."),
            "desc": s("add/update: optional description or notes."),
            "notify_minutes_before": {"type": "integer", "description": "add/update: optional notification this many minutes before (0..=40320)."}
        }, "required": ["action"]}}})
}

fn id_ok(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && id != "_sync"
        && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

fn next_id(host: &dyn Host) -> String {
    let unix_ms = host.now().map_or(0, |(t, _, _)| t.max(0) as u64) * 1000;
    let seq = NEXT_ID_SEQ.fetch_add(1, Ordering::Relaxed);
    format!("ag{}", unix_ms + seq)
}

fn fmt_local(unix: i64, all_day: bool) -> String {
    crate::time::format(unix, 0, "", if all_day { "%Y-%m-%d" } else { "%Y-%m-%dT%H:%M" })
}

fn parse_local_norm(s: &str) -> Result<(i64, bool, String), String> {
    let t = s.trim();
    let (unix, all_day) = crate::time::parse_local(t).ok_or_else(|| format!("time \"{t}\" is not YYYY-MM-DD[THH:MM]"))?;
    Ok((unix, all_day, fmt_local(unix, all_day)))
}

/// One hour after a local ISO time, or the next day for a date alone (all-day end is exclusive).
fn plus_hour_or_day(start: &str) -> Result<String, String> {
    let (unix, all_day, _) = parse_local_norm(start)?;
    Ok(fmt_local(unix + if all_day { 86_400 } else { 3600 }, all_day))
}

fn plus_10_min(start: &str) -> Result<String, String> {
    let (unix, all_day, _) = parse_local_norm(start)?;
    if all_day {
        Ok(fmt_local(unix + 86_400, true))
    } else {
        Ok(fmt_local(unix + 600, false))
    }
}

fn parse_range(from: &str, to: &str) -> Result<(i64, i64), String> {
    let (start, _, _) = parse_local_norm(from)?;
    let (end_base, to_day, _) = parse_local_norm(to)?;
    let end = if to_day {
        end_base + 86_400
    } else if to.trim().ends_with("T23:59") || to.trim().ends_with("T23:59:59") {
        end_base + 60
    } else {
        end_base
    };
    Ok((start, end.max(start)))
}

fn overlaps(ev_start: i64, ev_end: i64, range_start: i64, range_end: i64) -> bool {
    if ev_end <= ev_start {
        ev_start >= range_start && ev_start < range_end
    } else {
        ev_start < range_end && ev_end > range_start
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Freq {
    Daily,
    Weekly,
    Monthly,
    Yearly,
}

struct RRule {
    freq: Freq,
    interval: u32,
    count: Option<u32>,
    until: Option<i64>,
    byday: Vec<(Option<i32>, u32)>,
}

fn parse_wday(s: &str) -> Option<(Option<i32>, u32)> {
    let s = s.trim();
    if s.len() < 2 {
        return None;
    }
    let (ord_str, code) = s.split_at(s.len() - 2);
    let wday = match code {
        "SU" => 0,
        "MO" => 1,
        "TU" => 2,
        "WE" => 3,
        "TH" => 4,
        "FR" => 5,
        "SA" => 6,
        _ => return None,
    };
    let ord = if ord_str.is_empty() {
        None
    } else {
        Some(ord_str.parse::<i32>().ok()?)
    };
    Some((ord, wday))
}

fn parse_until(s: &str, offset: i32) -> Option<i64> {
    let s = s.trim();
    let utc = s.ends_with('Z');
    let raw = s.trim_end_matches('Z');
    if raw.len() == 8 {
        let iso = format!("{}-{}-{}", &raw[0..4], &raw[4..6], &raw[6..8]);
        let (u, _) = crate::time::parse_local(&iso)?;
        return Some(u + 86_399);
    }
    if raw.len() == 15 && raw.as_bytes()[8] == b'T' {
        let iso = format!(
            "{}-{}-{}T{}:{}:{}",
            &raw[0..4], &raw[4..6], &raw[6..8], &raw[9..11], &raw[11..13], &raw[13..15]
        );
        let (u, _) = crate::time::parse_local(&iso)?;
        return Some(if utc { u + offset as i64 } else { u });
    }
    None
}

fn parse_rrule(recurrence: &Value, offset: i32) -> Option<RRule> {
    let arr = recurrence.as_array()?;
    let rule = arr
        .iter()
        .filter_map(Value::as_str)
        .find_map(|s| {
            let t = s.trim();
            t.strip_prefix("RRULE:").or_else(|| t.contains("FREQ=").then_some(t))
        })?;
    let mut freq = None;
    let mut interval = 1u32;
    let mut count = None;
    let mut until = None;
    let mut byday = vec![];
    for part in rule.split(';') {
        let Some((k, v)) = part.split_once('=') else { continue };
        match k.trim() {
            "FREQ" => {
                freq = match v.trim() {
                    "DAILY" => Some(Freq::Daily),
                    "WEEKLY" => Some(Freq::Weekly),
                    "MONTHLY" => Some(Freq::Monthly),
                    "YEARLY" => Some(Freq::Yearly),
                    _ => None,
                };
            }
            "INTERVAL" => {
                if let Ok(n) = v.trim().parse::<u32>() {
                    interval = n.max(1);
                }
            }
            "COUNT" => {
                count = v.trim().parse::<u32>().ok().filter(|&n| n > 0);
            }
            "UNTIL" => {
                until = parse_until(v, offset);
            }
            "BYDAY" => {
                byday = v.split(',').filter_map(parse_wday).collect();
            }
            _ => {}
        }
    }
    Some(RRule { freq: freq?, interval, count, until, byday })
}

fn days_in_month(year: i64, month: u32) -> u32 {
    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => if leap { 29 } else { 28 },
        _ => 30,
    }
}

fn ymd_unix(year: i64, month: u32, day: u32) -> Option<i64> {
    crate::time::parse_local(&format!("{year:04}-{month:02}-{day:02}")).map(|(u, _)| u)
}

fn matches_monthly_byday(byday: &[(Option<i32>, u32)], day: u32, dim: u32, wday: u32) -> bool {
    byday.iter().any(|(ord, target)| {
        if *target != wday {
            return false;
        }
        match *ord {
            None => true,
            Some(n) if n > 0 => ((day - 1) / 7 + 1) as i32 == n,
            Some(n) if n < 0 => -(((dim - day) / 7 + 1) as i32) == n,
            Some(_) => false,
        }
    })
}

fn expand_occurrences(ev: &Value, range_start: i64, range_end: i64, offset: i32) -> Vec<(i64, i64, bool)> {
    let Some(start_str) = ev["start"].as_str() else { return vec![] };
    let Ok((start_unix, all_day, _)) = parse_local_norm(start_str) else { return vec![] };
    let end_unix = ev["end"]
        .as_str()
        .and_then(|s| parse_local_norm(s).ok().map(|(u, _, _)| u))
        .unwrap_or_else(|| start_unix + if all_day { 86_400 } else { 3600 });
    let dur = (end_unix - start_unix).max(0);
    let Some(rule) = parse_rrule(&ev["recurrence"], offset) else {
        return overlaps(start_unix, start_unix + dur, range_start, range_end)
            .then_some((start_unix, start_unix + dur, all_day))
            .into_iter()
            .collect();
    };
    if start_unix >= range_end {
        return vec![];
    }
    let mut out = vec![];
    let mut seen = 0u32;
    let mut push = |occ: i64| -> bool {
        if occ < start_unix {
            return true;
        }
        if rule.until.is_some_and(|u| occ > u) || occ >= range_end {
            return false;
        }
        seen += 1;
        if rule.count.is_some_and(|c| seen > c) {
            return false;
        }
        if overlaps(occ, occ + dur, range_start, range_end) {
            out.push((occ, occ + dur, all_day));
        }
        true
    };

    const MAX_STEPS: u32 = 50_000;
    let tm = crate::time::local(start_unix, 0);
    let tod = tm.hour as i64 * 3600 + tm.min as i64 * 60 + tm.sec as i64;
    match rule.freq {
        Freq::Daily => {
            for step in 0..MAX_STEPS {
                let occ = start_unix + (step as i64) * (rule.interval as i64) * 86_400;
                if !rule.byday.is_empty() {
                    let wd = crate::time::local(occ, 0).wday;
                    if !rule.byday.iter().any(|(_, w)| *w == wd) {
                        if rule.until.is_some_and(|u| occ > u) || occ >= range_end {
                            break;
                        }
                        continue;
                    }
                }
                if !push(occ) {
                    break;
                }
            }
        }
        Freq::Weekly => {
            if rule.byday.is_empty() {
                for step in 0..MAX_STEPS {
                    let occ = start_unix + (step as i64) * (rule.interval as i64) * 7 * 86_400;
                    if !push(occ) {
                        break;
                    }
                }
            } else {
                let start_day = start_unix - tod;
                let days_since_mon = ((tm.wday + 6) % 7) as i64;
                let week0_mon = start_day - days_since_mon * 86_400;
                'weekly: for step in 0..MAX_STEPS {
                    let week_mon = week0_mon + (step as i64) * (rule.interval as i64) * 7 * 86_400;
                    for d in 0..7i64 {
                        let day = week_mon + d * 86_400;
                        let wd = crate::time::local(day, 0).wday;
                        if rule.byday.iter().any(|(_, w)| *w == wd) && !push(day + tod) {
                            break 'weekly;
                        }
                    }
                }
            }
        }
        Freq::Monthly => {
            'monthly: for step in 0..MAX_STEPS {
                let total_months = (tm.year * 12 + (tm.month as i64 - 1)) + (step as i64) * (rule.interval as i64);
                let year = total_months.div_euclid(12);
                let month = (total_months.rem_euclid(12) + 1) as u32;
                let dim = days_in_month(year, month);
                if rule.byday.is_empty() {
                    if tm.day <= dim {
                        if let Some(d) = ymd_unix(year, month, tm.day) {
                            if !push(d + tod) {
                                break;
                            }
                        }
                    }
                } else {
                    for day in 1..=dim {
                        if let Some(d) = ymd_unix(year, month, day) {
                            let wd = crate::time::local(d, 0).wday;
                            if matches_monthly_byday(&rule.byday, day, dim, wd) && !push(d + tod) {
                                break 'monthly;
                            }
                        }
                    }
                }
            }
        }
        Freq::Yearly => {
            for step in 0..MAX_STEPS {
                let year = tm.year + (step as i64) * (rule.interval as i64);
                if tm.day <= days_in_month(year, tm.month) {
                    if let Some(d) = ymd_unix(year, tm.month, tm.day) {
                        if !push(d + tod) {
                            break;
                        }
                    }
                }
            }
        }
    }
    out
}

fn agenda_brief(id: &str, ev: &Value) -> Value {
    let start = ev["start"].as_str().unwrap_or("");
    let all_day = ev["all_day"].as_bool().unwrap_or(start.len() == 10);
    let mut m = Map::new();
    m.insert("id".into(), json!(id));
    m.insert("title".into(), json!(ev["title"].as_str().unwrap_or("")));
    m.insert("start".into(), json!(start));
    m.insert("end".into(), json!(ev["end"].as_str().unwrap_or("")));
    m.insert("all_day".into(), json!(all_day));
    if let Some(l) = ev["location"].as_str().filter(|l| !l.is_empty()) {
        m.insert("location".into(), json!(l));
    }
    if let Some(d) = ev["desc"].as_str().filter(|d| !d.is_empty()) {
        m.insert("desc".into(), json!(d));
    }
    Value::Object(m)
}

const LOCAL: &str = "agenda";
const PENDING: &str = "agenda_pending";

enum CallErr {
    Client(String),
    Offline(String),
}

fn load_agenda(host: &dyn Host) -> Map<String, Value> {
    host.load(LOCAL).and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

fn save_agenda(host: &dyn Host, map: &Map<String, Value>) -> Result<(), String> {
    host.store(LOCAL, &Value::Object(map.clone()).to_string())
}

fn load_pending(host: &dyn Host) -> Vec<String> {
    host.load(PENDING).and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

fn save_pending(host: &dyn Host, pending: &[String]) -> Result<(), String> {
    host.store(PENDING, &json!(pending).to_string())
}

fn queue_pending(host: &dyn Host, id: &str) -> Result<(), String> {
    let mut pending = load_pending(host);
    if !pending.iter().any(|p| p == id) {
        pending.push(id.to_string());
        save_pending(host, &pending)?;
    }
    Ok(())
}

fn call(http: &dyn Http, key: &str, offset: i32, method: &str, url: &str, body: Option<&Value>) -> Result<Value, CallErr> {
    let auth = format!("Bearer {key}");
    let tz = offset.to_string();
    let h = [
        ("Authorization", auth.as_str()),
        ("User-Agent", crate::net::UA),
        ("Content-Type", "application/json"),
        ("Accept", "application/json"),
        ("X-Timezone-Offset", tz.as_str()),
    ];
    let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
    let (status, bytes) = http.send(method, url, &h, &body).map_err(|e| CallErr::Offline(format!("{url}: {e}")))?;
    if status == 204 {
        return Ok(Value::Null);
    }
    if !(200..300).contains(&status) {
        let text = String::from_utf8_lossy(&bytes);
        let msg = format!("{url} → HTTP {status}: {}", text.chars().take(500).collect::<String>());
        return Err(if (400..500).contains(&status) { CallErr::Client(msg) } else { CallErr::Offline(msg) });
    }
    serde_json::from_slice(&bytes).map_err(|e| CallErr::Client(format!("{url}: JSON rusak: {e}")))
}

/// Flushes queued local changes (`PUT /agenda`). Returns `Ok(true)` when nothing remains pending, `Ok(false)` when offline.
fn sync_pending(http: &dyn Http, key: &str, offset: i32, url: &str, host: &dyn Host) -> Result<bool, String> {
    let pending = load_pending(host);
    if pending.is_empty() {
        return Ok(true);
    }
    let cached = load_agenda(host);
    let mut patch = Map::new();
    for id in &pending {
        patch.insert(id.clone(), cached.get(id).cloned().unwrap_or(Value::Null));
    }
    match call(http, key, offset, "PUT", url, Some(&Value::Object(patch))) {
        Ok(resp) => {
            save_pending(host, &[])?;
            if let Some(map) = resp.as_object() {
                save_agenda(host, map)?;
            }
            Ok(true)
        }
        Err(CallErr::Offline(e)) => {
            host.event(crate::Event::Log(format!("agenda belum tersinkron: {e}")));
            Ok(false)
        }
        Err(CallErr::Client(e)) => Err(e),
    }
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    let url = agenda_url(cfg).ok_or("the calendar works only when signed in to Sora (not with own API keys)")?;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let offset = host.now().map_or(7 * 3600, |(_, o, _)| o);
    let now_s = host.now().map_or(0, |(t, _, _)| t.max(0) as u64);
    let key = &cfg.llm.key;
    let need = |k: &str| -> Result<String, String> { Some(arg(k)).filter(|v| !v.is_empty()).ok_or(format!("`{k}` is required")) };
    match arg("action").as_str() {
        "list" => {
            let (range_start, range_end) = parse_range(&need("from")?, &need("to")?)?;
            let synced = sync_pending(http, key, offset, &url, host)?;
            let mut offline = !synced;
            let agenda_map = if synced {
                match call(http, key, offset, "GET", &url, None) {
                    Ok(Value::Object(map)) => {
                        save_agenda(host, &map)?;
                        map
                    }
                    Ok(_) => Map::new(),
                    Err(CallErr::Client(e)) => return Err(e),
                    Err(CallErr::Offline(e)) => {
                        host.event(crate::Event::Log(format!("agenda offline: {e}")));
                        offline = true;
                        load_agenda(host)
                    }
                }
            } else {
                load_agenda(host)
            };
            let mut entries: Vec<(i64, bool, String, Value)> = vec![];
            for (id, ev) in &agenda_map {
                if id == "_sync" || !ev.is_object() {
                    continue;
                }
                for (occ_start, occ_end, all_day) in expand_occurrences(ev, range_start, range_end, offset) {
                    let start_s = fmt_local(occ_start, all_day);
                    let end_s = fmt_local(occ_end, all_day);
                    let title = ev["title"].as_str().unwrap_or("").to_string();
                    let mut m = Map::new();
                    m.insert("id".into(), json!(id));
                    m.insert("title".into(), json!(title));
                    m.insert("start".into(), json!(start_s));
                    m.insert("end".into(), json!(end_s));
                    m.insert("all_day".into(), json!(all_day));
                    m.insert("source".into(), json!("agenda"));
                    if let Some(l) = ev["location"].as_str().filter(|l| !l.is_empty()) {
                        m.insert("location".into(), json!(l));
                    }
                    if let Some(d) = ev["desc"].as_str().filter(|d| !d.is_empty()) {
                        m.insert("desc".into(), json!(d));
                    }
                    entries.push((occ_start, !all_day, title.to_lowercase(), Value::Object(m)));
                }
            }
            if let Some(nurl) = notes_url(cfg) {
                let mut lists_opt: Option<Map<String, Value>> = None;
                let daftar_pending_empty = host
                    .load("daftar_pending")
                    .and_then(|s| serde_json::from_str::<Vec<String>>(&s).ok())
                    .is_none_or(|p| p.is_empty());
                if !offline && daftar_pending_empty {
                    match call(http, key, offset, "GET", &nurl, None) {
                        Ok(Value::Object(lists)) => lists_opt = Some(lists),
                        Ok(_) => {}
                        Err(CallErr::Client(e)) => return Err(e),
                        Err(CallErr::Offline(e)) => {
                            host.event(crate::Event::Log(format!("daftar offline: {e}")));
                            offline = true;
                        }
                    }
                }
                if lists_opt.is_none() {
                    lists_opt = host.load("daftar").and_then(|s| serde_json::from_str::<Map<String, Value>>(&s).ok());
                }
                if let Some(lists) = lists_opt {
                    for (list_name, val) in lists {
                        let label = if list_name == INBOX { MAIN } else { list_name.as_str() };
                        let Some(arr) = val.as_array() else { continue };
                        for raw in arr {
                            let Some(item) = Item::parse(raw) else { continue };
                            for it in std::iter::once(&item).chain(item.sub.iter()) {
                                if it.due.is_empty() {
                                    continue;
                                }
                                let Ok((due_unix, all_day, start_s)) = parse_local_norm(&it.due) else { continue };
                                let end_unix = due_unix + if all_day { 86_400 } else { 3600 };
                                if !overlaps(due_unix, end_unix, range_start, range_end) {
                                    continue;
                                }
                                let end_s = fmt_local(end_unix, all_day);
                                let mut m = Map::new();
                                m.insert("list".into(), json!(label));
                                m.insert("done".into(), json!(it.done));
                                m.insert("title".into(), json!(it.text));
                                m.insert("start".into(), json!(start_s));
                                m.insert("end".into(), json!(end_s));
                                m.insert("all_day".into(), json!(all_day));
                                m.insert("source".into(), json!("todo"));
                                if !it.desc.is_empty() {
                                    m.insert("desc".into(), json!(it.desc));
                                }
                                entries.push((due_unix, !all_day, it.text.to_lowercase(), Value::Object(m)));
                            }
                        }
                    }
                }
            }
            entries.sort_by(|a, b| (a.0, a.1, &a.2).cmp(&(b.0, b.1, &b.2)));
            let events: Vec<Value> = entries.into_iter().map(|(_, _, _, v)| v).collect();
            let mut out = json!({"events": events});
            if offline {
                out["offline"] = json!(true);
            }
            Ok(out.to_string())
        }
        a @ ("add" | "remind") => {
            let title = need("title")?;
            let (_, all_day, start) = parse_local_norm(&need("start")?)?;
            let end = if a == "remind" {
                plus_10_min(&start)?
            } else if arg("end").is_empty() {
                plus_hour_or_day(&start)?
            } else {
                parse_local_norm(&arg("end"))?.2
            };
            let id = next_id(host);
            let mut ev = json!({
                "title": title,
                "start": start,
                "end": end,
                "all_day": all_day,
                "updated": now_s,
            });
            if a == "remind" {
                ev["notify_minutes_before"] = json!(0);
            } else if let Some(m) = args["notify_minutes_before"].as_i64() {
                ev["notify_minutes_before"] = json!(m.clamp(0, 40320));
            }
            if !arg("location").is_empty() {
                ev["location"] = json!(arg("location"));
            }
            if !arg("desc").is_empty() {
                ev["desc"] = json!(arg("desc"));
            }
            let synced = sync_pending(http, key, offset, &url, host)?;
            if synced {
                let payload = json!({ &id: ev });
                match call(http, key, offset, "PUT", &url, Some(&payload)) {
                    Ok(resp) => {
                        let saved = resp.get(&id).filter(|v| v.is_object()).unwrap_or(&ev);
                        let mut cached = resp.as_object().filter(|m| !m.is_empty()).cloned().unwrap_or_else(|| load_agenda(host));
                        cached.insert(id.clone(), saved.clone());
                        save_agenda(host, &cached)?;
                        return Ok(json!({"added": agenda_brief(&id, saved)}).to_string());
                    }
                    Err(CallErr::Client(e)) => return Err(e),
                    Err(CallErr::Offline(e)) => host.event(crate::Event::Log(format!("agenda belum tersinkron: {e}"))),
                }
            }
            let mut cached = load_agenda(host);
            cached.insert(id.clone(), ev.clone());
            save_agenda(host, &cached)?;
            queue_pending(host, &id)?;
            Ok(json!({"added": agenda_brief(&id, &ev), "offline": true}).to_string())
        }
        "update" => {
            let id = need("id")?;
            if !id_ok(&id) {
                return Err(format!("bad agenda event id \"{id}\" (if this is a to-do item with source:\"todo\", use the daftar tool instead)"));
            }
            let has_notify = args.get("notify_minutes_before").and_then(Value::as_i64);
            if arg("title").is_empty()
                && arg("start").is_empty()
                && arg("end").is_empty()
                && arg("location").is_empty()
                && arg("desc").is_empty()
                && has_notify.is_none()
            {
                return Err("update needs something to change: title, start, end, location, desc or notify_minutes_before".into());
            }
            let synced = sync_pending(http, key, offset, &url, host)?;
            let mut offline = !synced;
            let mut existing = if synced {
                match call(http, key, offset, "GET", &url, None) {
                    Ok(Value::Object(map)) => {
                        save_agenda(host, &map)?;
                        map
                    }
                    Ok(_) => Map::new(),
                    Err(CallErr::Client(e)) => return Err(e),
                    Err(CallErr::Offline(e)) => {
                        host.event(crate::Event::Log(format!("agenda offline: {e}")));
                        offline = true;
                        load_agenda(host)
                    }
                }
            } else {
                load_agenda(host)
            };
            let mut ev = existing
                .get(&id)
                .filter(|v| v.is_object())
                .cloned()
                .ok_or_else(|| format!("no agenda event \"{id}\" (if this is a to-do item from list with source:\"todo\", use the daftar tool instead)"))?;
            if !arg("title").is_empty() {
                ev["title"] = json!(arg("title"));
            }
            if !arg("start").is_empty() {
                let (_, all_day, start) = parse_local_norm(&arg("start"))?;
                let end = if arg("end").is_empty() { plus_hour_or_day(&start)? } else { parse_local_norm(&arg("end"))?.2 };
                ev["start"] = json!(start);
                ev["end"] = json!(end);
                ev["all_day"] = json!(all_day);
            } else if !arg("end").is_empty() {
                ev["end"] = json!(parse_local_norm(&arg("end"))?.2);
            }
            if !arg("location").is_empty() {
                if arg("location") == "none" {
                    ev.as_object_mut().map(|o| o.remove("location"));
                } else {
                    ev["location"] = json!(arg("location"));
                }
            }
            if !arg("desc").is_empty() {
                if arg("desc") == "none" {
                    ev.as_object_mut().map(|o| o.remove("desc"));
                } else {
                    ev["desc"] = json!(arg("desc"));
                }
            }
            if let Some(m) = has_notify {
                ev["notify_minutes_before"] = json!(m.clamp(0, 40320));
            }
            ev["updated"] = json!(now_s);
            if !offline {
                let payload = json!({ &id: ev });
                match call(http, key, offset, "PUT", &url, Some(&payload)) {
                    Ok(resp) => {
                        let saved = resp.get(&id).filter(|v| v.is_object()).unwrap_or(&ev);
                        let mut cached = resp.as_object().filter(|m| !m.is_empty()).cloned().unwrap_or(existing);
                        cached.insert(id.clone(), saved.clone());
                        save_agenda(host, &cached)?;
                        return Ok(json!({"updated": agenda_brief(&id, saved)}).to_string());
                    }
                    Err(CallErr::Client(e)) => return Err(e),
                    Err(CallErr::Offline(e)) => host.event(crate::Event::Log(format!("agenda belum tersinkron: {e}"))),
                }
            }
            existing.insert(id.clone(), ev.clone());
            save_agenda(host, &existing)?;
            queue_pending(host, &id)?;
            Ok(json!({"updated": agenda_brief(&id, &ev), "offline": true}).to_string())
        }
        "delete" => {
            let id = need("id")?;
            if !id_ok(&id) {
                return Err(format!("bad agenda event id \"{id}\" (if this is a to-do item with source:\"todo\", use the daftar tool instead)"));
            }
            if sync_pending(http, key, offset, &url, host)? {
                let payload = json!({ &id: Value::Null });
                match call(http, key, offset, "PUT", &url, Some(&payload)) {
                    Ok(resp) => {
                        let mut cached = resp.as_object().cloned().unwrap_or_else(|| load_agenda(host));
                        cached.remove(&id);
                        save_agenda(host, &cached)?;
                        return Ok(json!({"deleted": id}).to_string());
                    }
                    Err(CallErr::Client(e)) => return Err(e),
                    Err(CallErr::Offline(e)) => host.event(crate::Event::Log(format!("agenda belum tersinkron: {e}"))),
                }
            }
            let mut cached = load_agenda(host);
            cached.remove(&id);
            save_agenda(host, &cached)?;
            queue_pending(host, &id)?;
            Ok(json!({"deleted": id, "offline": true}).to_string())
        }
        other => Err(format!("unknown action \"{other}\"")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::FakeHost;
    use std::sync::atomic::{AtomicBool, AtomicU16};
    use std::sync::Mutex;

    type SeenCall = (String, String, Vec<(String, String)>, String);

    #[derive(Default)]
    struct AgendaSrv {
        agenda: Mutex<Map<String, Value>>,
        notes: Mutex<Map<String, Value>>,
        seen: Mutex<Vec<SeenCall>>,
        down: AtomicBool,
        status_override: AtomicU16,
    }

    impl Http for AgendaSrv {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert!(headers.contains(&("Authorization", "Bearer tok")));
            assert!(headers.contains(&("Accept", "application/json")));
            let body_str = String::from_utf8_lossy(body).into_owned();
            let hdrs: Vec<(String, String)> = headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
            self.seen.lock().unwrap().push((method.into(), url.into(), hdrs, body_str));
            if self.down.load(Ordering::Relaxed) {
                return Err("offline".into());
            }
            let st = self.status_override.load(Ordering::Relaxed);
            if st != 0 {
                return Ok((st, br#"{"error":"bad"}"#.to_vec()));
            }
            if url.ends_with("/notes") {
                return Ok((200, Value::Object(self.notes.lock().unwrap().clone()).to_string().into_bytes()));
            }
            if url.ends_with("/agenda") {
                let mut ag = self.agenda.lock().unwrap();
                if method == "PUT" {
                    let Value::Object(patch) = serde_json::from_slice(body).unwrap() else { panic!("object") };
                    for (k, v) in patch {
                        if v.is_null() {
                            ag.remove(&k);
                        } else {
                            ag.insert(k, v);
                        }
                    }
                }
                return Ok((200, Value::Object(ag.clone()).to_string().into_bytes()));
            }
            panic!("unexpected url {url}");
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    fn cfg(server: bool) -> Config {
        let mut c = crate::config::parse_config(
            "LLM_PROVIDER=OPENROUTER\nOPENROUTER_BASE_URL=https://x\nOPENROUTER_API_KEY=tok\nOPENROUTER_MODEL=m\nTAVILY_API_KEY=t\n\
             LOKASI=a\nWAKE_WORD=w\nSTT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g\nGROQ_API_KEY=k\nGROQ_STT_MODEL=s\n",
        )
        .unwrap();
        if server {
            c.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        }
        c
    }

    fn v(s: Result<String, String>) -> Value {
        serde_json::from_str(&s.unwrap()).unwrap()
    }

    #[test]
    fn times_and_defaults() {
        assert_eq!(plus_hour_or_day("2026-11-21T23:30").unwrap(), "2026-11-22T00:30");
        assert_eq!(plus_hour_or_day("2026-11-30").unwrap(), "2026-12-01");
        assert_eq!(plus_10_min("2026-11-21T20:00").unwrap(), "2026-11-21T20:10");
        assert!(parse_local_norm("besok").is_err());
    }

    #[test]
    fn list_merges_agenda_and_dated_todos_chronologically() {
        let srv = AgendaSrv::default();
        srv.agenda.lock().unwrap().insert(
            "_sync".into(),
            json!({"tz_offset": 25200}),
        );
        srv.agenda.lock().unwrap().insert(
            "ag1".into(),
            json!({"title": "Meeting tim", "start": "2026-11-21T09:00", "end": "2026-11-21T10:00", "all_day": false, "location": "Kantor"}),
        );
        srv.agenda.lock().unwrap().insert(
            "ag_multi".into(),
            json!({"title": "Konferensi", "start": "2026-11-20", "end": "2026-11-23", "all_day": true, "desc": "3 hari"}),
        );
        srv.agenda.lock().unwrap().insert(
            "ag_other".into(),
            json!({"title": "Minggu depan", "start": "2026-11-28T09:00", "end": "2026-11-28T10:00", "all_day": false}),
        );
        srv.notes.lock().unwrap().insert(
            INBOX.into(),
            json!([
                {"text": "Bayar listrik", "due": "2026-11-21T08:00", "done": false, "desc": "PLN"},
                {"text": "Tanpa tanggal"},
                {"text": "Proyek", "due": "2026-11-21", "done": true, "sub": [
                    {"text": "Kirim draft", "due": "2026-11-21T14:00", "done": false}
                ]}
            ]),
        );

        let (h, c) = (FakeHost::default(), cfg(true));
        let res = v(run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-21", "to": "2026-11-21"})));
        let events = res["events"].as_array().unwrap();
        assert_eq!(events.len(), 5, "{events:?}");
        // Multi-day all-day event (starts Nov 20, spans Nov 21) sorts first, then Nov 21 all-day todo, then timed items
        assert_eq!(events[0]["id"], "ag_multi");
        assert_eq!(events[0]["source"], "agenda");
        assert_eq!(events[0]["desc"], "3 hari");
        assert_eq!(events[1], json!({"list": MAIN, "done": true, "title": "Proyek", "start": "2026-11-21", "end": "2026-11-22", "all_day": true, "source": "todo"}));
        assert_eq!(events[2], json!({"list": MAIN, "done": false, "title": "Bayar listrik", "start": "2026-11-21T08:00", "end": "2026-11-21T09:00", "all_day": false, "source": "todo", "desc": "PLN"}));
        assert_eq!(events[3], json!({"id": "ag1", "title": "Meeting tim", "start": "2026-11-21T09:00", "end": "2026-11-21T10:00", "all_day": false, "source": "agenda", "location": "Kantor"}));
        assert_eq!(events[4], json!({"list": MAIN, "done": false, "title": "Kirim draft", "start": "2026-11-21T14:00", "end": "2026-11-21T15:00", "all_day": false, "source": "todo"}));

        let seen = srv.seen.lock().unwrap().clone();
        assert!(seen.iter().all(|(_, u, _, _)| !u.contains("/calendar/")), "zero /calendar/ calls");
        assert!(seen.iter().all(|(_, _, hdrs, _)| hdrs.contains(&("X-Timezone-Offset".into(), "25200".into()))));
    }

    #[test]
    fn rrule_expansion_daily_weekly_monthly_yearly() {
        let srv = AgendaSrv::default();
        srv.agenda.lock().unwrap().insert(
            "d1".into(),
            json!({"title": "Standup", "start": "2026-11-02T09:00", "end": "2026-11-02T09:15", "all_day": false, "recurrence": ["RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,WE;COUNT=4"]}),
        );
        srv.agenda.lock().unwrap().insert(
            "d2".into(),
            json!({"title": "Minum vitamin", "start": "2026-11-01", "end": "2026-11-02", "all_day": true, "recurrence": ["RRULE:FREQ=DAILY;INTERVAL=2;UNTIL=20261105"]}),
        );
        srv.agenda.lock().unwrap().insert(
            "m1".into(),
            json!({"title": "Gajian", "start": "2026-09-25", "end": "2026-09-26", "all_day": true, "recurrence": ["RRULE:FREQ=MONTHLY;INTERVAL=1"]}),
        );
        srv.agenda.lock().unwrap().insert(
            "y1".into(),
            json!({"title": "Anniv", "start": "2024-11-10", "end": "2024-11-11", "all_day": true, "recurrence": ["RRULE:FREQ=YEARLY"]}),
        );
        let (h, c) = (FakeHost::default(), cfg(true));
        let res = v(run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-01", "to": "2026-11-30"})));
        let events = res["events"].as_array().unwrap();
        let titles_starts: Vec<(&str, &str)> = events
            .iter()
            .map(|e| (e["title"].as_str().unwrap(), e["start"].as_str().unwrap()))
            .collect();
        assert_eq!(
            titles_starts,
            vec![
                ("Minum vitamin", "2026-11-01"),
                ("Standup", "2026-11-02T09:00"),
                ("Minum vitamin", "2026-11-03"),
                ("Standup", "2026-11-04T09:00"),
                ("Minum vitamin", "2026-11-05"),
                ("Standup", "2026-11-09T09:00"),
                ("Anniv", "2026-11-10"),
                ("Standup", "2026-11-11T09:00"), // COUNT=4 stops before Nov 16
                ("Gajian", "2026-11-25"),
            ]
        );
    }

    #[test]
    fn crud_and_remind_through_agenda_endpoint() {
        let srv = AgendaSrv::default();
        let (h, c) = (FakeHost::default(), cfg(true));
        let added = v(run(&c, &srv, &h, &json!({
            "action": "add", "title": "Gym", "start": "2026-11-21T17:00",
            "location": "FitHub", "desc": "Latihan kaki", "notify_minutes_before": 15
        })));
        let id1 = added["added"]["id"].as_str().unwrap().to_string();
        assert!(id1.starts_with("ag"));
        assert_eq!(added["added"]["end"], "2026-11-21T18:00");
        assert_eq!(added["added"]["all_day"], false);
        assert_eq!(added["added"]["location"], "FitHub");
        assert_eq!(added["added"]["desc"], "Latihan kaki");

        let rem = v(run(&c, &srv, &h, &json!({"action": "remind", "title": "Minum obat", "start": "2026-11-21T20:00"})));
        let id2 = rem["added"]["id"].as_str().unwrap().to_string();
        assert_ne!(id1, id2, "rapid calls produce distinct ids");
        assert_eq!(rem["added"]["end"], "2026-11-21T20:10");
        assert_eq!(srv.agenda.lock().unwrap()[&id2]["notify_minutes_before"], 0);

        let upd = v(run(&c, &srv, &h, &json!({"action": "update", "id": id1, "start": "2026-11-22", "desc": "none"})));
        assert_eq!(upd["updated"]["start"], "2026-11-22");
        assert_eq!(upd["updated"]["end"], "2026-11-23");
        assert_eq!(upd["updated"]["all_day"], true);
        assert!(upd["updated"].get("desc").is_none());

        assert_eq!(v(run(&c, &srv, &h, &json!({"action": "delete", "id": id1}))), json!({"deleted": id1}));
        assert!(!srv.agenda.lock().unwrap().contains_key(&id1));
    }

    #[test]
    fn bad_input_and_signed_out() {
        let (srv, h, c) = (AgendaSrv::default(), FakeHost::default(), cfg(true));
        let bad_del = run(&c, &srv, &h, &json!({"action": "delete", "id": "../acl"})).unwrap_err();
        assert!(bad_del.contains("bad agenda event id") && bad_del.contains("daftar"), "{bad_del}");
        assert!(run(&c, &srv, &h, &json!({"action": "delete", "id": "_sync"})).unwrap_err().contains("bad agenda event id"));
        assert!(run(&c, &srv, &h, &json!({"action": "update", "id": "ag1"})).is_err());
        assert!(run(&c, &srv, &h, &json!({"action": "add", "title": "x"})).unwrap_err().contains("`start`"));
        assert!(run(&c, &srv, &h, &json!({"action": "fly"})).is_err());
        assert!(srv.seen.lock().unwrap().is_empty(), "nothing sent for bad input");

        // update on missing id returns error with daftar hint after GET /agenda
        let miss = run(&c, &srv, &h, &json!({"action": "update", "id": "missing", "title": "x"})).unwrap_err();
        assert!(miss.contains("no agenda event") && miss.contains("daftar"), "{miss}");
        assert!(run(&cfg(false), &srv, &h, &json!({"action": "list"})).unwrap_err().contains("signed in"));
    }

    #[test]
    fn offline_cache_list_and_pending_queue_flush_when_back_online() {
        let srv = AgendaSrv::default();
        srv.agenda.lock().unwrap().insert(
            "ag_srv".into(),
            json!({"title": "Rapat lama", "start": "2026-11-21T09:00", "end": "2026-11-21T10:00", "all_day": false}),
        );
        srv.agenda.lock().unwrap().insert(
            "ag_del".into(),
            json!({"title": "Batalin", "start": "2026-11-21T11:00", "end": "2026-11-21T12:00", "all_day": false}),
        );
        let (h, c) = (FakeHost::default(), cfg(true));
        h.store("daftar", &json!({INBOX: [{"text": "Bayar air", "due": "2026-11-21T13:00"}]}).to_string()).unwrap();

        // Warm cache while online
        let online_list = v(run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-21", "to": "2026-11-21"})));
        assert!(online_list.get("offline").is_none());
        assert!(h.load("agenda").is_some(), "online GET caches agenda locally");

        // Go offline: add, remind, update, delete, list
        srv.down.store(true, Ordering::Relaxed);
        let added = v(run(&c, &srv, &h, &json!({"action": "add", "title": "Kopi", "start": "2026-11-21T15:00"})));
        assert_eq!(added["offline"], true);
        let add_id = added["added"]["id"].as_str().unwrap().to_string();

        let rem = v(run(&c, &srv, &h, &json!({"action": "remind", "title": "Obat", "start": "2026-11-21T16:00"})));
        assert_eq!(rem["offline"], true);
        let rem_id = rem["added"]["id"].as_str().unwrap().to_string();

        let upd = v(run(&c, &srv, &h, &json!({"action": "update", "id": "ag_srv", "title": "Rapat baru"})));
        assert_eq!(upd["offline"], true);
        assert_eq!(upd["updated"]["title"], "Rapat baru");

        let del = v(run(&c, &srv, &h, &json!({"action": "delete", "id": "ag_del"})));
        assert_eq!(del, json!({"deleted": "ag_del", "offline": true}));

        let pending: Vec<String> = serde_json::from_str(&h.load("agenda_pending").unwrap()).unwrap();
        assert_eq!(pending, vec![add_id.clone(), rem_id.clone(), "ag_srv".to_string(), "ag_del".to_string()]);

        let off_list = v(run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-21", "to": "2026-11-21"})));
        assert_eq!(off_list["offline"], true);
        let titles: Vec<&str> = off_list["events"].as_array().unwrap().iter().map(|e| e["title"].as_str().unwrap()).collect();
        assert_eq!(titles, vec!["Rapat baru", "Bayar air", "Kopi", "Obat"]);

        // Server hasn't received offline writes yet
        assert!(srv.agenda.lock().unwrap().contains_key("ag_del"));
        assert!(!srv.agenda.lock().unwrap().contains_key(&add_id));

        // Back online: another device added ag_other on server; next list flushes pending BEFORE GET
        srv.down.store(false, Ordering::Relaxed);
        srv.agenda.lock().unwrap().insert(
            "ag_other".into(),
            json!({"title": "Dari HP lain", "start": "2026-11-21T18:00", "end": "2026-11-21T19:00", "all_day": false}),
        );
        srv.seen.lock().unwrap().clear();

        let back = v(run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-21", "to": "2026-11-21"})));
        assert!(back.get("offline").is_none());
        let titles_back: Vec<&str> = back["events"].as_array().unwrap().iter().map(|e| e["title"].as_str().unwrap()).collect();
        assert_eq!(titles_back, vec!["Rapat baru", "Kopi", "Obat", "Dari HP lain"]);
        assert_eq!(load_pending(&h), Vec::<String>::new());

        let seen = srv.seen.lock().unwrap().clone();
        assert_eq!(seen[0].0, "PUT");
        assert!(seen[0].1.ends_with("/agenda"));
        assert_eq!(seen[1].0, "GET");
        assert!(seen[1].1.ends_with("/agenda"));
    }

    #[test]
    fn http_4xx_is_not_treated_as_offline() {
        let srv = AgendaSrv::default();
        srv.status_override.store(401, Ordering::Relaxed);
        let (h, c) = (FakeHost::default(), cfg(true));
        h.store("agenda", r#"{"ag1":{"title":"Cached","start":"2026-11-21T09:00","end":"2026-11-21T10:00"}}"#).unwrap();

        let err_list = run(&c, &srv, &h, &json!({"action": "list", "from": "2026-11-21", "to": "2026-11-21"})).unwrap_err();
        assert!(err_list.contains("HTTP 401"), "{err_list}");

        let err_add = run(&c, &srv, &h, &json!({"action": "add", "title": "Test", "start": "2026-11-21T10:00"})).unwrap_err();
        assert!(err_add.contains("HTTP 401"), "{err_add}");
        assert!(load_pending(&h).is_empty());
    }
}
