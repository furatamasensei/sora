//! What a confirmed plan really did (specs/012 FR-018): every ran call's reply is compared with the plan, cell by
//! cell, so the summary states only facts read back from the file.
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Value};

/// The error values a cell may show instead of a result (research.md R10).
const ERRORS: [&str; 10] = ["#REF!", "#VALUE!", "#N/A", "#DIV/0!", "#NAME?", "#NUM!", "#NULL!", "#ERROR!", "#SPILL!", "#CALC!"];

/// A summary line per checked fact, in plan order. `ran`: each call that finished, with its reply; `stopped`: the
/// line naming the step that did not run (the caller knows why).
pub fn lines(cfg: &Config, http: &dyn Http, host: &dyn Host, ran: &[(String, Value, String)], stopped: Option<String>) -> Vec<String> {
    let mut out = vec![];
    for (i, (name, args, reply)) in ran.iter().enumerate() {
        match name.as_str() {
            "sheets_batch" => batch(args, reply, &mut out),
            "sheets_create" | "sheets_append" => written(cfg, http, host, name, args, reply, &mut out),
            _ => out.push(format!("Langkah {} ({name}) selesai tanpa error", i + 1)),
        }
    }
    if let Some(line) = stopped {
        out.push(line);
    }
    out
}

/// `sheets_batch`: each op against its result and the tab list read after the batch.
fn batch(args: &Value, reply: &str, out: &mut Vec<String>) {
    let Ok(v) = serde_json::from_str::<Value>(reply) else {
        out.push("jawaban server tidak terbaca; perubahan tidak diperiksa".into());
        return;
    };
    let results = v["results"].as_array();
    let tabs = v["tabs"].as_array();
    let ran = results.map_or(0, Vec::len);
    for (i, op) in args["ops"].as_array().into_iter().flatten().enumerate() {
        // an op the server did not get to changed nothing: say so, never compare it as if it ran
        if i >= ran {
            let why = match v["failed"]["index"].as_u64() {
                Some(f) if f as usize == i => format!("gagal: {}", plain(v["failed"]["code"].as_str().unwrap_or(""))),
                _ => "tidak dijalankan".into(),
            };
            out.push(format!("Perubahan ke-{} {why}; perubahan sesudahnya tidak dijalankan", i + 1));
            break;
        }
        let r = results.and_then(|r| r.get(i)).cloned().unwrap_or(Value::Null);
        match op["op"].as_str().unwrap_or("") {
            "write" => write(op, &r, out),
            "clear" => clear(op, &r, out),
            "duplicate_tab" => created(op, tabs, out),
            "rename_tab" => renamed(op, tabs, out),
            other => out.push(format!("op {other:?} tidak dikenal; tidak diperiksa")),
        }
    }
}

/// A server code in the owner's words (FR-016: no codes on screen).
fn plain(code: &str) -> &'static str {
    match code {
        "integration_file_unreachable" => "file ini tidak bisa dibuka dengan akses Sora",
        "integration_needs_reconnect" => "Google Sheets perlu dihubungkan ulang",
        "invalid_input" => "isi perubahannya tidak valid",
        "google_unavailable" => "Google sedang tidak bisa dihubungi",
        _ => "penyebabnya tidak dilaporkan server",
    }
}

fn write(op: &Value, r: &Value, out: &mut Vec<String>) {
    let range = op["range"].as_str().unwrap_or("").trim();
    let (col, row) = start(range);
    let tab = range.rsplit_once('!').map_or(String::new(), |(t, _)| format!("{t}!"));
    let (cells, bad) = compare(&grid(&op["values"]), &grid(&r["stored"]), &grid(&r["shown"]), &tab, col, row, out);
    if cells > 0 && bad == 0 {
        out.push(format!("{range} ditulis ({cells} sel)"));
    }
}

fn clear(op: &Value, r: &Value, out: &mut Vec<String>) {
    let range = op["range"].as_str().unwrap_or("").trim();
    let left = grid(&r["shown"]).iter().flatten().filter(|c| !text(c).is_empty()).count();
    if left == 0 {
        out.push(format!("{range} dikosongkan"));
    } else {
        out.push(format!("{range} belum kosong: {left} sel masih berisi"));
    }
}

fn created(op: &Value, tabs: Option<&Vec<Value>>, out: &mut Vec<String>) {
    let title = op["title"].as_str().unwrap_or("").trim();
    let from = op["from"].as_str().unwrap_or("").trim();
    match tabs {
        None => out.push("daftar tab tidak terbaca; tab baru tidak diperiksa".into()),
        Some(t) if t.iter().any(|x| x["title"].as_str().unwrap_or("").trim() == title) => out.push(format!("Tab \"{title}\" dibuat dari \"{from}\"")),
        Some(_) => out.push(format!("Tab \"{title}\" tidak ada setelah perubahan")),
    }
}

fn renamed(op: &Value, tabs: Option<&Vec<Value>>, out: &mut Vec<String>) {
    let title = op["title"].as_str().unwrap_or("").trim();
    let old = op["tab"].as_str().unwrap_or("").trim();
    match tabs {
        None => out.push("daftar tab tidak terbaca; penggantian nama tidak diperiksa".into()),
        Some(t) if t.iter().any(|x| x["title"].as_str().unwrap_or("").trim() == title) => out.push(format!("Tab \"{old}\" diganti nama menjadi \"{title}\"")),
        Some(_) => out.push(format!("Tab \"{title}\" tidak ada setelah penggantian nama")),
    }
}

/// `sheets_create` / `sheets_append`: the planned rows are read back from the tab (create from A1, append as the
/// last rows) and compared with what the plan wrote.
fn written(cfg: &Config, http: &dyn Http, host: &dyn Host, name: &str, args: &Value, reply: &str, out: &mut Vec<String>) {
    let v: Value = serde_json::from_str(reply).unwrap_or(Value::Null);
    let id = if name == "sheets_create" { v["id"].as_str() } else { args["id"].as_str() };
    let Some(id) = id else {
        out.push("id spreadsheet tidak terbaca; isi tidak diperiksa".into());
        return;
    };
    let tab = args["tab"].as_str().unwrap_or("");
    let read = crate::integrations::run(cfg, http, host, "sheets_read", &json!({"id": id, "tab": tab})).ok();
    let Some(g) = read.and_then(|r| serde_json::from_str::<Value>(&r.text).ok()) else {
        out.push("isi file belum bisa dibaca ulang; hasil tulis tidak diperiksa".into());
        return;
    };
    let rows = grid(&g["rows"]);
    // what Google keeps: a formula as text, a number as the exact `n` (never the formatted "1,000"), else the text
    let stored: Vec<Vec<Value>> = rows
        .iter()
        .map(|r| r.iter().map(|c| if c["f"].is_string() { c["f"].clone() } else if c["n"].is_number() { c["n"].clone() } else { c["v"].clone() }).collect())
        .collect();
    let shown: Vec<Vec<Value>> = rows.iter().map(|r| r.iter().map(|c| c["v"].clone()).collect()).collect();
    let planned = grid(&args["rows"]);
    if planned.is_empty() {
        out.push("rencana tidak menulis baris apa pun".into());
        return;
    }
    let row = if name == "sheets_create" {
        0
    } else {
        // the planned rows are the last non-empty rows of the tab
        let last = rows.iter().rposition(|r| r.iter().any(|c| !text(&c["v"]).is_empty() || !text(&c["f"]).is_empty())).map_or(0, |i| i + 1);
        last.saturating_sub(planned.len())
    };
    let title = g["tab"].as_str().unwrap_or("");
    let (cells, bad) = compare(&planned, &stored, &shown, &format!("'{title}'!"), 0, row, out);
    if cells > 0 && bad == 0 {
        out.push(format!("'{title}'!{} ditulis ({cells} sel)", area(&planned, row)));
    }
}

/// The planned cells against the stored ones, naming every mismatch and error cell.
fn compare(planned: &[Vec<Value>], stored: &[Vec<Value>], shown: &[Vec<Value>], tab: &str, col: usize, row: usize, out: &mut Vec<String>) -> (usize, usize) {
    let (mut cells, mut bad) = (0, 0);
    for (ri, prow) in planned.iter().enumerate() {
        for (ci, p) in prow.iter().enumerate() {
            cells += 1;
            let name = format!("{tab}{}", a1(col + ci, row + ri));
            let s = at(stored, ri, ci);
            if let Some(e) = error(&at(shown, ri, ci)) {
                bad += 1;
                // a live cross-file reference needs the owner's one-time access in Google Sheets (research.md R9)
                let note = if e == "#REF!" && text(&s).to_uppercase().contains("IMPORTRANGE") { ": perlu izin akses sekali di Google Sheets" } else { "" };
                out.push(format!("{name} menampilkan {e}{note}"));
            } else if !same(p, &s) {
                bad += 1;
                out.push(format!("{name} disimpan sebagai {}, bukan {}", shown_text(&s), shown_text(p)));
            }
        }
    }
    (cells, bad)
}

/// One planned cell against what Google stored: a formula exactly, a number numerically, anything else trimmed.
fn same(planned: &Value, stored: &Value) -> bool {
    let p = match planned {
        Value::Null => return text(stored).is_empty(),
        Value::Number(n) => return close(n.as_f64().unwrap_or(f64::NAN), number(&text(stored))),
        Value::Bool(b) => return text(stored).eq_ignore_ascii_case(if *b { "TRUE" } else { "FALSE" }),
        Value::String(s) => s.trim().to_string(),
        other => other.to_string(),
    };
    if p.is_empty() {
        return text(stored).is_empty();
    }
    if p.starts_with('=') {
        return text(stored) == p;
    }
    match number(&p) {
        Some(a) => close(a, number(&text(stored))),
        None => text(stored) == p,
    }
}

/// `10%` → 0.1; a formatted date or text is not a number.
fn number(s: &str) -> Option<f64> {
    let t = s.trim();
    let (t, scale) = match t.strip_suffix('%') {
        Some(rest) => (rest.trim(), 0.01),
        None => (t, 1.0),
    };
    t.parse::<f64>().ok().map(|v| v * scale)
}

fn close(a: f64, b: Option<f64>) -> bool {
    b.is_some_and(|b| (a - b).abs() <= 1e-9 * a.abs().max(1.0))
}

fn error(v: &Value) -> Option<&'static str> {
    let t = text(v);
    ERRORS.iter().copied().find(|e| *e == t)
}

fn text(v: &Value) -> String {
    match v {
        Value::Null => String::new(),
        Value::String(s) => s.trim().to_string(),
        Value::Number(n) => n.to_string(),
        Value::Bool(b) => b.to_string(),
        other => other.to_string(),
    }
}

/// How a cell reads in a summary line: text quoted, an empty cell named as such.
fn shown_text(v: &Value) -> String {
    match v {
        Value::Null => "(kosong)".into(),
        Value::String(s) if s.trim().is_empty() => "(kosong)".into(),
        Value::String(s) => format!("\"{}\"", s.trim()),
        other => text(other),
    }
}

/// `[[cell, ...], ...]` as rows of cells.
fn grid(v: &Value) -> Vec<Vec<Value>> {
    v.as_array().into_iter().flatten().map(|r| r.as_array().cloned().unwrap_or_default()).collect()
}

fn at(rows: &[Vec<Value>], ri: usize, ci: usize) -> Value {
    rows.get(ri).and_then(|r| r.get(ci)).cloned().unwrap_or(Value::Null)
}

/// The first cell of a range (`'Tab'!B3:D9` → column 1, row 2).
fn start(range: &str) -> (usize, usize) {
    let cell = range.rsplit_once('!').map_or(range, |(_, c)| c);
    let cell = cell.split(':').next().unwrap_or("").trim();
    let letters: String = cell.chars().take_while(char::is_ascii_alphabetic).collect();
    let digits: String = cell.chars().skip_while(char::is_ascii_alphabetic).take_while(char::is_ascii_digit).collect();
    if letters.is_empty() || digits.is_empty() {
        return (0, 0);
    }
    let col = letters.to_ascii_uppercase().bytes().fold(0usize, |a, b| a * 26 + (b - b'A' + 1) as usize) - 1;
    (col, digits.parse::<usize>().unwrap_or(1).saturating_sub(1))
}

fn a1(col: usize, row: usize) -> String {
    let (mut n, mut s) = (col + 1, String::new());
    while n > 0 {
        s.insert(0, (b'A' + ((n - 1) % 26) as u8) as char);
        n = (n - 1) / 26;
    }
    format!("{s}{}", row + 1)
}

/// `A1:B2` for the planned rows starting at `row`.
fn area(planned: &[Vec<Value>], row: usize) -> String {
    let cols = planned.iter().map(Vec::len).max().unwrap_or(1).max(1);
    format!("{}:{}", a1(0, row), a1(cols - 1, row + planned.len() - 1))
}