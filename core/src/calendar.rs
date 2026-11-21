//! The account's Google Calendar (`kalender`), through the Sorarin server's `/calendar/events`, so the phone,
//! computers and glasses all see and change the same events, with or without the phone. The phone app connects
//! the calendar once; until then the server answers 409.
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Map, Value};

/// The calendar endpoint, when this device talks to the Sorarin server (like [`crate::lists::notes_url`]).
pub fn calendar_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/calendar/events", crate::pairing::SERVER))
}

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    json!({"type": "function", "function": {"name": "kalender",
        "description": "The user's Google Calendar, on every device. list events in a time range; add an event; \
            update or delete one by the id from list; remind = an event that notifies the user at a time (for \
            \"remind me to …\", also \"in 10 minutes\": compute from the current time). Times are local, \
            ISO 8601 like 2026-11-21T15:30 (a date alone = all day).",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["list", "add", "update", "delete", "remind"]},
            "from": s("list: range start."),
            "to": s("list: range end."),
            "id": s("update/delete: the event id from list."),
            "title": s("add/remind/update: the event's title, in the user's words."),
            "start": s("add/update: start; remind: when to notify."),
            "end": s("add/update: end (default: one hour after start)."),
            "location": s("add/update: optional place."),
            "notify_minutes_before": {"type": "integer", "description": "add: optional notification this many minutes before."}
        }, "required": ["action"]}}})
}

/// `2026-11-21T15:30` + offset → `2026-11-21T15:30:00+07:00`; a time that already has a zone stays as it is.
fn rfc3339(local: &str, offset_secs: i32) -> Result<String, String> {
    let t = local.trim();
    let (date, time) = t.split_once('T').ok_or_else(|| format!("time \"{t}\" needs a date and a time (YYYY-MM-DDTHH:MM)"))?;
    if time.ends_with('Z') || time.contains('+') || time.matches('-').count() > 0 {
        return Ok(t.to_string());
    }
    let time = if time.len() == 5 { format!("{time}:00") } else { time.to_string() };
    let (sign, o) = if offset_secs < 0 { ('-', -offset_secs) } else { ('+', offset_secs) };
    Ok(format!("{date}T{time}{sign}{:02}:{:02}", o / 3600, o / 60 % 60))
}

/// Google's start/end for a local time: `{"date"}` for a date alone (all day), else `{"dateTime"}`.
fn when(local: &str, offset: i32) -> Result<Value, String> {
    if local.trim().len() == 10 { Ok(json!({"date": local.trim()})) } else { Ok(json!({"dateTime": rfc3339(local, offset)?})) }
}

/// One hour after a local ISO time, or the next day for a date alone (Google's all-day end is exclusive).
fn plus_hour_or_day(start: &str) -> Result<String, String> {
    let (unix, all_day) = crate::time::parse_local(start.trim()).ok_or_else(|| format!("time \"{start}\" is not YYYY-MM-DD[THH:MM]"))?;
    Ok(if all_day { crate::time::format(unix + 86_400, 0, "", "%Y-%m-%d") } else { crate::time::format(unix + 3600, 0, "", "%Y-%m-%dT%H:%M") })
}

/// Compact events for the model: id, title, start, end, place.
fn brief(items: &Value) -> Value {
    let pick = |e: &Value, k: &str| e[k]["dateTime"].as_str().or(e[k]["date"].as_str()).unwrap_or("").to_string();
    Value::Array(
        items
            .as_array()
            .map(|a| a.iter().map(|e| {
                let mut m = Map::new();
                m.insert("id".into(), e["id"].clone());
                m.insert("title".into(), json!(e["summary"].as_str().unwrap_or("")));
                m.insert("start".into(), json!(pick(e, "start")));
                m.insert("end".into(), json!(pick(e, "end")));
                if let Some(l) = e["location"].as_str().filter(|l| !l.is_empty()) {
                    m.insert("location".into(), json!(l));
                }
                Value::Object(m)
            }).collect())
            .unwrap_or_default(),
    )
}

fn call(http: &dyn Http, key: &str, method: &str, url: &str, body: Option<&Value>) -> Result<Value, String> {
    let auth = format!("Bearer {key}");
    let h = [("Authorization", auth.as_str()), ("User-Agent", crate::net::UA), ("Content-Type", "application/json")];
    let (status, bytes) = http.send(method, url, &h, &body.map(|b| b.to_string().into_bytes()).unwrap_or_default())?;
    if status == 409 {
        return Err("Google Calendar is not connected yet: the user connects it once in the Sora phone app".into());
    }
    if status == 204 {
        return Ok(Value::Null);
    }
    crate::net::json_reply(url, Ok((status, bytes)))
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    let url = calendar_url(cfg).ok_or("the calendar works only when signed in to Sora (not with own API keys)")?;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let offset = host.now().map_or(0, |(_, o, _)| o);
    let key = &cfg.llm.key;
    let need = |k: &str| -> Result<String, String> { Some(arg(k)).filter(|v| !v.is_empty()).ok_or(format!("`{k}` is required")) };
    let id_ok = |id: &str| id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_');
    match arg("action").as_str() {
        "list" => {
            let q = [("timeMin", rfc3339(&need("from")?, offset)?), ("timeMax", rfc3339(&need("to")?, offset)?)];
            let qs: Vec<String> = q.iter().map(|(k, v)| format!("{k}={}", crate::net::encode(v))).collect();
            let v = call(http, key, "GET", &format!("{url}?singleEvents=true&orderBy=startTime&maxResults=50&{}", qs.join("&")), None)?;
            Ok(json!({"events": brief(&v["items"])}).to_string())
        }
        a @ ("add" | "remind") => {
            let title = need("title")?;
            let start = need("start")?;
            let end = if a == "remind" || arg("end").is_empty() { plus_hour_or_day(&start)? } else { arg("end") };
            let mut ev = json!({"summary": title, "start": when(&start, offset)?, "end": when(&end, offset)?});
            if a == "remind" {
                // a short slot that notifies right at its start
                ev["end"] = when(&crate::time::format(crate::time::parse_local(&start).ok_or("bad start")?.0 + 600, 0, "", "%Y-%m-%dT%H:%M"), offset)?;
                ev["reminders"] = json!({"useDefault": false, "overrides": [{"method": "popup", "minutes": 0}]});
            } else if let Some(m) = args["notify_minutes_before"].as_i64() {
                ev["reminders"] = json!({"useDefault": false, "overrides": [{"method": "popup", "minutes": m.clamp(0, 40320)}]});
            }
            if !arg("location").is_empty() {
                ev["location"] = json!(arg("location"));
            }
            let v = call(http, key, "POST", &url, Some(&ev))?;
            Ok(json!({"added": brief(&json!([v]))[0]}).to_string())
        }
        "update" => {
            let id = need("id")?;
            if !id_ok(&id) {
                return Err(format!("bad event id \"{id}\""));
            }
            let mut patch = Map::new();
            if !arg("title").is_empty() {
                patch.insert("summary".into(), json!(arg("title")));
            }
            if !arg("start").is_empty() {
                patch.insert("start".into(), when(&arg("start"), offset)?);
                let end = if arg("end").is_empty() { plus_hour_or_day(&arg("start"))? } else { arg("end") };
                patch.insert("end".into(), when(&end, offset)?);
            } else if !arg("end").is_empty() {
                patch.insert("end".into(), when(&arg("end"), offset)?);
            }
            if !arg("location").is_empty() {
                patch.insert("location".into(), json!(arg("location")));
            }
            if patch.is_empty() {
                return Err("update needs something to change: title, start, end or location".into());
            }
            let v = call(http, key, "PATCH", &format!("{url}/{id}"), Some(&Value::Object(patch)))?;
            Ok(json!({"updated": brief(&json!([v]))[0]}).to_string())
        }
        "delete" => {
            let id = need("id")?;
            if !id_ok(&id) {
                return Err(format!("bad event id \"{id}\""));
            }
            call(http, key, "DELETE", &format!("{url}/{id}"), None)?;
            Ok(json!({"deleted": id}).to_string())
        }
        other => Err(format!("unknown action \"{other}\"")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::FakeHost;
    use std::sync::Mutex;

    /// The server's `/calendar/events`: records "METHOD url body", answers like Google.
    #[derive(Default)]
    struct Cal {
        seen: Mutex<Vec<String>>,
        status: Mutex<u16>,
    }

    impl Http for Cal {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert!(headers.contains(&("Authorization", "Bearer tok")));
            self.seen.lock().unwrap().push(format!("{method} {url} {}", String::from_utf8_lossy(body)));
            let st = *self.status.lock().unwrap();
            if st != 0 {
                return Ok((st, br#"{"error":"calendar not connected"}"#.to_vec()));
            }
            let reply = match method {
                "GET" => json!({"items": [{"id": "e1", "summary": "Rapat", "start": {"dateTime": "2026-11-21T09:00:00+07:00"},
                    "end": {"dateTime": "2026-11-21T10:00:00+07:00"}, "location": "Kantor"},
                    {"id": "e2", "summary": "Libur", "start": {"date": "2026-11-22"}, "end": {"date": "2026-11-23"}}]}),
                "DELETE" => return Ok((204, vec![])),
                _ => {
                    let mut v: Value = serde_json::from_slice(body).unwrap();
                    v["id"] = json!("e9");
                    v
                }
            };
            Ok((200, reply.to_string().into_bytes()))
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
    fn times_get_the_local_offset() {
        assert_eq!(rfc3339("2026-11-21T15:30", 7 * 3600).unwrap(), "2026-11-21T15:30:00+07:00");
        assert_eq!(rfc3339("2026-11-21T15:30:10", -5 * 3600 - 1800).unwrap(), "2026-11-21T15:30:10-05:30");
        assert_eq!(rfc3339("2026-11-21T15:30:00Z", 7 * 3600).unwrap(), "2026-11-21T15:30:00Z");
        assert!(rfc3339("besok", 0).is_err());
        assert_eq!(plus_hour_or_day("2026-11-21T23:30").unwrap(), "2026-11-22T00:30");
        assert_eq!(plus_hour_or_day("2026-11-30").unwrap(), "2026-12-01");
    }

    #[test]
    fn crud_through_the_server() {
        let (http, h, c) = (Cal::default(), FakeHost::default(), cfg(true));
        let base = format!("{}/calendar/events", crate::pairing::SERVER);
        let list = v(run(&c, &http, &h, &json!({"action": "list", "from": "2026-11-21T00:00", "to": "2026-11-22T00:00"})));
        assert_eq!(list["events"][0], json!({"id": "e1", "title": "Rapat", "start": "2026-11-21T09:00:00+07:00",
            "end": "2026-11-21T10:00:00+07:00", "location": "Kantor"}));
        assert_eq!(list["events"][1]["start"], "2026-11-22", "all-day events keep their date");
        let added = v(run(&c, &http, &h, &json!({"action": "add", "title": "Gym", "start": "2026-11-21T17:00", "notify_minutes_before": 15})));
        assert_eq!(added["added"]["id"], "e9");
        v(run(&c, &http, &h, &json!({"action": "remind", "title": "Minum obat", "start": "2026-11-21T20:00"})));
        v(run(&c, &http, &h, &json!({"action": "update", "id": "e1", "start": "2026-11-21T10:00"})));
        assert_eq!(v(run(&c, &http, &h, &json!({"action": "delete", "id": "e1"}))), json!({"deleted": "e1"}));
        let seen = http.seen.lock().unwrap().clone();
        // FakeHost's clock is UTC+7
        assert!(seen[0].starts_with(&format!("GET {base}?singleEvents=true&orderBy=startTime&maxResults=50&timeMin=2026-11-21T00%3A00%3A00%2B07%3A00&timeMax=")), "{}", seen[0]);
        let add: Value = serde_json::from_str(seen[1].splitn(3, ' ').nth(2).unwrap()).unwrap();
        assert_eq!(add["start"], json!({"dateTime": "2026-11-21T17:00:00+07:00"}));
        assert_eq!(add["end"], json!({"dateTime": "2026-11-21T18:00:00+07:00"}), "one hour by default");
        assert_eq!(add["reminders"]["overrides"][0]["minutes"], 15);
        let remind: Value = serde_json::from_str(seen[2].splitn(3, ' ').nth(2).unwrap()).unwrap();
        assert_eq!(remind["reminders"]["overrides"][0], json!({"method": "popup", "minutes": 0}));
        assert_eq!(remind["end"], json!({"dateTime": "2026-11-21T20:10:00+07:00"}));
        assert!(seen[3].starts_with(&format!("PATCH {base}/e1 ")) && seen[3].contains("11:00:00+07:00"), "{}", seen[3]);
        assert_eq!(seen[4], format!("DELETE {base}/e1 "));
    }

    #[test]
    fn bad_input_and_not_connected() {
        let (http, h, c) = (Cal::default(), FakeHost::default(), cfg(true));
        assert!(run(&c, &http, &h, &json!({"action": "delete", "id": "../acl"})).unwrap_err().contains("bad event id"));
        assert!(run(&c, &http, &h, &json!({"action": "update", "id": "e1"})).is_err());
        assert!(run(&c, &http, &h, &json!({"action": "add", "title": "x"})).unwrap_err().contains("`start`"));
        assert!(run(&c, &http, &h, &json!({"action": "fly"})).is_err());
        assert!(http.seen.lock().unwrap().is_empty(), "nothing sent for bad input");
        *http.status.lock().unwrap() = 409;
        let e = run(&c, &http, &h, &json!({"action": "list", "from": "2026-11-21T00:00", "to": "2026-11-22T00:00"})).unwrap_err();
        assert!(e.contains("not connected"), "{e}");
        assert!(run(&cfg(false), &http, &h, &json!({"action": "list"})).unwrap_err().contains("signed in"));
    }
}
