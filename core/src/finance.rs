//! The user's money records (`keuangan`): income and spending, monthly budgets per category, and merchant → category
//! rules learned from the user's corrections, kept on the Sorarin server (`/finance`, sealed there) so the app's
//! dashboard shows what Sora wrote.
use crate::config::Config;
use crate::{Host, Http};
use serde_json::{json, Map, Value};

pub const OUT_CATS: [&str; 15] = [
    "Makan & Minum", "Belanja Harian", "Transportasi", "Tagihan & Utilitas", "Tempat Tinggal", "Kesehatan", "Pendidikan",
    "Hiburan", "Langganan", "Belanja", "Keluarga", "Sosial & Donasi", "Cicilan & Utang", "Tabungan & Investasi", "Lainnya",
];
pub const IN_CATS: [&str; 6] = ["Gaji", "Bonus", "Usaha", "Investasi", "Transfer Masuk", "Lainnya"];
/// The mirror records of debts (`crate::debts`): money that changed hands as a loan, never spending or income, so every
/// summary skips it.
pub const LOAN_CAT: &str = "Pinjaman";
const METHODS: [&str; 5] = ["tunai", "debit", "kredit", "ewallet", "transfer"];

pub fn finance_url(cfg: &Config) -> Option<String> {
    cfg.llm.url.starts_with(crate::pairing::SERVER).then(|| format!("{}/finance", crate::pairing::SERVER))
}

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    let mut cats: Vec<&str> = OUT_CATS.to_vec();
    cats.extend(IN_CATS.iter().filter(|c| !OUT_CATS.contains(c)));
    json!({"type": "function", "function": {"name": "keuangan",
        "description": "The user's money records, shown in the app's finance dashboard. add records one income or \
            expense the user mentions (\"tadi makan bakso 25 ribu\", \"gajian 8 juta\"); list shows records; summary \
            gives totals per category for a period with budgets; update fixes a record (a new category for a merchant \
            is remembered for next time); delete removes one; budget sets a category's monthly budget (0 removes it). \
            Pick the category that fits best yourself: income uses Gaji/Bonus/Usaha/Investasi/Transfer Masuk/Lainnya, \
            spending the others. Ask only when the amount is unclear.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "list", "summary", "update", "delete", "budget"]},
            "id": s("update/delete: the record's id from list."),
            "type": {"type": "string", "enum": ["out", "in"], "description": "add: out = spending (default), in = income."},
            "amount": {"type": "integer", "description": "add/update/budget: whole rupiah, e.g. \"25 ribu\" = 25000, \"1,5 juta\" = 1500000."},
            "cat": {"type": "string", "enum": cats, "description": "add/update/budget/list: the category."},
            "merchant": s("add/update: the shop, app or person (\"Indomaret\", \"GoFood\", \"Pak Budi\"), when said."),
            "note": s("add/update: what it was for, short (\"bakso\", \"bensin\")."),
            "need": {"type": "boolean", "description": "add/update, spending: true = a need (food, bills, transport to work), false = a want (snacks, hobbies, eating out for fun)."},
            "method": {"type": "string", "enum": METHODS, "description": "add/update: how it was paid, when said."},
            "at": s("add/update: the day, YYYY-MM-DD (default today); \"kemarin\" = yesterday."),
            "from": s("list/summary: first day YYYY-MM-DD (default the 1st of this month)."),
            "to": s("list/summary: last day YYYY-MM-DD (default today)."),
            "query": s("list: words to find in merchant or note."),
            "ulang": {"type": "boolean", "description": "add: true only when the user says it is another purchase than one already recorded (same shop, day and amount)."}
        }, "required": ["action"]}}})
}

pub(crate) fn call(http: &dyn Http, url: &str, key: &str, method: &str, body: Option<&Value>) -> Result<Map<String, Value>, String> {
    let auth = format!("Bearer {key}");
    let h = [("Authorization", auth.as_str()), ("User-Agent", crate::net::UA), ("Content-Type", "application/json"), ("Accept", "application/json")];
    let body = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
    match crate::net::json_reply(url, http.send(method, url, &h, &body))? {
        Value::Object(m) => Ok(m),
        _ => Err("finance: unexpected reply".into()),
    }
}

/// `m_<slug>`: the id of a merchant's learned rule (the app makes the same).
pub fn rule_id(merchant: &str) -> String {
    let mut s = String::new();
    for c in merchant.trim().to_lowercase().chars() {
        if c.is_ascii_alphanumeric() {
            s.push(c);
        } else if !s.ends_with('-') {
            s.push('-');
        }
    }
    format!("m_{}", s.trim_matches('-').chars().take(60).collect::<String>())
}

/// `at` as the app reads it, `YYYY-MM-DD[THH:MM]` (zero-padded); None for anything else ("kemarin").
pub(crate) fn norm_day(s: &str) -> Option<String> {
    let (date, time) = s.trim().split_once('T').map_or((s.trim(), None), |(d, t)| (d, Some(t)));
    let p: Vec<u32> = date.split('-').map(|x| x.parse().ok()).collect::<Option<_>>()?;
    let [y, m, d] = p[..] else { return None };
    if !(1970..=9999).contains(&y) || !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    let day = format!("{y:04}-{m:02}-{d:02}");
    match time.map(|t| t.split(':').map(|x| x.parse::<u32>().ok()).collect::<Option<Vec<_>>>()) {
        None => Some(day),
        Some(Some(hm)) if hm.len() >= 2 && hm[0] < 24 && hm[1] < 60 => Some(format!("{day}T{:02}:{:02}", hm[0], hm[1])),
        _ => None,
    }
}

fn is_txn(m: &Value) -> bool {
    m["type"].is_string()
}

fn brief(id: &str, m: &Value) -> Value {
    let mut o = json!({"id": id, "type": m["type"], "amount": m["amount"], "cat": m["cat"], "at": m["at"]});
    for k in ["merchant", "note"] {
        if m[k].is_string() {
            o[k] = m[k].clone();
        }
    }
    o
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    let url = finance_url(cfg).ok_or("finance works only when signed in to Sora (not with own API keys)")?;
    let key = &cfg.llm.key;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let (now, offset) = host.now().map(|(t, o, _)| (t, o)).ok_or("the device clock is not set yet; try again in a moment")?;
    let today = crate::time::format(now, offset, "", "%Y-%m-%d");
    let put = |update: Map<String, Value>| call(http, &url, key, "PUT", Some(&Value::Object(update)));
    let all = call(http, &url, key, "GET", None)?;
    let cat_ok = |c: &str, kind: &str| if kind == "in" { IN_CATS.contains(&c) } else { OUT_CATS.contains(&c) };
    let amount = || args["amount"].as_f64().filter(|a| *a >= 0.0).map(|a| a.round() as u64);
    let (from, to) = (
        Some(arg("from")).filter(|s| !s.is_empty()).unwrap_or_else(|| format!("{}01", &today[..8])),
        Some(arg("to")).filter(|s| !s.is_empty()).unwrap_or_else(|| today.clone()),
    );
    let in_period = |m: &Value| {
        let d = m["at"].as_str().unwrap_or("");
        let d = &d[..d.len().min(10)];
        d >= from.as_str() && d <= to.as_str()
    };
    let at = match arg("at") {
        a if a.is_empty() => None,
        a => Some(norm_day(&a).ok_or_else(|| format!("`at` \"{a}\" must be YYYY-MM-DD; work out the date yourself (today is {today})"))?),
    };
    // fields add and update share; the merchant's learned category wins over the guessed one
    let fill = |m: &mut Value| {
        if let Some(a) = &at {
            m["at"] = json!(a);
        }
        for k in ["merchant", "note"] {
            if !arg(k).is_empty() {
                m[k] = json!(arg(k));
            }
        }
        if METHODS.contains(&arg("method").as_str()) {
            m["method"] = json!(arg("method"));
        }
        if let Some(n) = args["need"].as_bool().filter(|_| m["type"] == "out") {
            m["need"] = json!(n);
        }
        m["updated"] = json!(now.max(0));
    };
    match arg("action").as_str() {
        "add" => {
            let kind = if arg("type") == "in" { "in" } else { "out" };
            let amount = amount().filter(|a| *a > 0).ok_or("add needs a positive `amount` in rupiah")?;
            let mut cat = Some(arg("cat")).filter(|c| cat_ok(c, kind)).unwrap_or_else(|| "Lainnya".into());
            let rule = all.get(&rule_id(&arg("merchant"))).filter(|_| !arg("merchant").is_empty());
            let learned = rule.and_then(|r| r["cat"].as_str()).filter(|c| cat_ok(c, kind));
            if let Some(c) = learned {
                cat = c.to_string();
            }
            let mut m = json!({"type": kind, "amount": amount, "cat": cat, "at": today, "src": "sora"});
            fill(&mut m);
            // the same shop, day and amount is the same purchase (a receipt already in Keuangan): say so, add nothing,
            // unless the user says it is another one (`ulang`)
            let shop = arg("merchant").to_lowercase();
            if !shop.is_empty() && args["ulang"].as_bool() != Some(true) {
                let day = |v: &Value| v["at"].as_str().unwrap_or("").chars().take(10).collect::<String>();
                let same = all.iter().find(|(_, o)| {
                    is_txn(o)
                        && o["type"] == m["type"]
                        && o["amount"] == m["amount"]
                        && day(o) == day(&m)
                        && o["merchant"].as_str().is_some_and(|x| x.trim().to_lowercase() == shop)
                });
                if let Some((k, o)) = same {
                    return Ok(json!({
                        "sudah_ada": brief(k, o),
                        "catatan": "Sudah tercatat, tidak dicatat ulang. Bilang ke pengguna; tambahkan lagi (ulang: true) hanya kalau dia bilang ini pembelian lain."
                    })
                    .to_string());
                }
            }
            let tag: u32 = format!("{amount}{}", arg("note")).bytes().fold(0u32, |h, b| h.wrapping_mul(31).wrapping_add(b as u32)) % 10_000;
            let mut id = format!("t{}_{tag}", now.max(0) * 1000);
            // the same thing twice in one second (two coffees) is two records
            for n in 1.. {
                if !all.contains_key(&id) {
                    break;
                }
                id = format!("t{}_{tag}_{n}", now.max(0) * 1000);
            }
            put(Map::from_iter([(id.clone(), m.clone())]))?;
            Ok(json!({"added": brief(&id, &m), "category_from_history": learned.is_some()}).to_string())
        }
        "list" => {
            let q = arg("query").to_lowercase();
            let mut v: Vec<(&String, &Value)> = all
                .iter()
                .filter(|(_, m)| is_txn(m) && in_period(m))
                .filter(|(_, m)| arg("cat").is_empty() || m["cat"] == arg("cat"))
                .filter(|(_, m)| q.is_empty() || format!("{} {}", m["merchant"].as_str().unwrap_or(""), m["note"].as_str().unwrap_or("")).to_lowercase().contains(&q))
                .collect();
            v.sort_by(|a, b| b.1["at"].as_str().cmp(&a.1["at"].as_str()).then(b.0.cmp(a.0)));
            let total = v.len();
            Ok(json!({"from": from, "to": to, "count": total, "records": v.into_iter().take(30).map(|(k, m)| brief(k, m)).collect::<Vec<_>>()}).to_string())
        }
        "summary" => {
            let (mut inc, mut out, mut by_cat) = (0u64, 0u64, Map::new());
            for m in all.values().filter(|m| is_txn(m) && in_period(m) && m["cat"] != LOAN_CAT) {
                let a = m["amount"].as_u64().unwrap_or(0);
                if m["type"] == "in" {
                    inc += a;
                } else {
                    out += a;
                    let c = m["cat"].as_str().unwrap_or("Lainnya").to_string();
                    let prev = by_cat.get(&c).and_then(Value::as_u64).unwrap_or(0);
                    by_cat.insert(c, json!(prev + a));
                }
            }
            let budgets: Vec<Value> = all
                .values()
                .filter(|b| b["budget"] == true)
                .map(|b| json!({"cat": b["cat"], "budget": b["amount"], "spent": by_cat.get(b["cat"].as_str().unwrap_or("")).cloned().unwrap_or(json!(0))}))
                .collect();
            Ok(json!({"from": from, "to": to, "income": inc, "spending": out, "net": inc as i64 - out as i64, "spending_by_category": by_cat, "budgets": budgets}).to_string())
        }
        "update" => {
            let id = arg("id");
            let mut m = all.get(&id).filter(|m| is_txn(m)).cloned().ok_or_else(|| format!("no record \"{id}\"; use list for its id"))?;
            let kind = m["type"].as_str().unwrap_or("out").to_string();
            let mut update = Map::new();
            if let Some(a) = amount().filter(|a| *a > 0) {
                m["amount"] = json!(a);
            }
            fill(&mut m);
            let cat = arg("cat");
            if !cat.is_empty() {
                if !cat_ok(&cat, &kind) {
                    return Err(format!("\"{cat}\" is not a {} category", if kind == "in" { "income" } else { "spending" }));
                }
                m["cat"] = json!(cat);
                // a correction teaches the merchant's category for next time
                if let Some(merchant) = m["merchant"].as_str().filter(|s| !s.trim().is_empty()) {
                    update.insert(rule_id(merchant), json!({"rule": true, "merchant": merchant, "cat": cat}));
                }
            }
            update.insert(id.clone(), m.clone());
            put(update)?;
            Ok(json!({"updated": brief(&id, &m)}).to_string())
        }
        "delete" => {
            let id = arg("id");
            let m = all.get(&id).filter(|m| is_txn(m)).ok_or_else(|| format!("no record \"{id}\"; use list for its id"))?;
            put(Map::from_iter([(id.clone(), Value::Null)]))?;
            Ok(json!({"deleted": brief(&id, m)}).to_string())
        }
        "budget" => {
            let cat = arg("cat");
            if !OUT_CATS.contains(&cat.as_str()) {
                return Err("budget needs a spending `cat`".into());
            }
            let a = amount().ok_or("budget needs `amount` (0 removes it)")?;
            let id = format!("budget_{}", rule_id(&cat).trim_start_matches("m_"));
            put(Map::from_iter([(id, if a == 0 { Value::Null } else { json!({"budget": true, "cat": cat, "amount": a}) })]))?;
            Ok(json!({"budget": cat, "amount": a}).to_string())
        }
        other => Err(format!("unknown action \"{other}\"")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::{own_keys, FakeHost};
    use std::sync::Mutex;

    /// The server's `/finance`: an object merged per id, `null` deletes.
    #[derive(Default)]
    struct Fin(Mutex<Map<String, Value>>);

    impl Http for Fin {
        fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            assert_eq!(url, format!("{}/finance", crate::pairing::SERVER));
            assert!(headers.contains(&("Authorization", "Bearer k")));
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

    fn setup() -> (Config, Fin, FakeHost) {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        (cfg, Fin::default(), FakeHost::default())
    }

    fn v(s: Result<String, String>) -> Value {
        serde_json::from_str(&s.unwrap()).unwrap()
    }

    #[test]
    fn add_records_and_applies_merchant_memory() {
        let (cfg, srv, h) = setup();
        srv.0.lock().unwrap().insert("m_gofood".into(), json!({"rule": true, "merchant": "GoFood", "cat": "Hiburan"}));
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let r = v(run(json!({"action": "add", "amount": 25000, "cat": "Makan & Minum", "merchant": "Bakso Pak Kumis", "need": true})));
        assert_eq!(r["added"]["cat"], "Makan & Minum");
        assert_eq!(r["added"]["at"], "2026-11-17");
        let r = v(run(json!({"action": "add", "amount": 60000, "cat": "Makan & Minum", "merchant": "gofood"})));
        assert_eq!((r["added"]["cat"].as_str(), r["category_from_history"].as_bool()), (Some("Hiburan"), Some(true)));
        let r = v(run(json!({"action": "add", "type": "in", "amount": 8_000_000, "cat": "Makan & Minum"})));
        assert_eq!(r["added"]["cat"], "Lainnya", "a spending category never lands on income");
        assert!(run(json!({"action": "add", "amount": 0})).is_err());
        let saved: Vec<Value> = srv.0.lock().unwrap().values().filter(|m| m["src"] == "sora").cloned().collect();
        assert_eq!(saved.len(), 3);
        assert!(saved.iter().any(|m| m["need"] == true && m["merchant"] == "Bakso Pak Kumis"));
    }

    #[test]
    fn summary_totals_by_category() {
        let (cfg, srv, h) = setup();
        {
            let mut m = srv.0.lock().unwrap();
            m.insert("t1".into(), json!({"type": "out", "amount": 20000, "cat": "Makan & Minum", "at": "2026-11-03"}));
            m.insert("t2".into(), json!({"type": "out", "amount": 30000, "cat": "Makan & Minum", "at": "2026-11-10T12:00"}));
            m.insert("t3".into(), json!({"type": "in", "amount": 100000, "cat": "Gaji", "at": "2026-11-01"}));
            m.insert("t4".into(), json!({"type": "out", "amount": 99999, "cat": "Hiburan", "at": "2026-10-31"}));
            m.insert("budget_makan-minum".into(), json!({"budget": true, "cat": "Makan & Minum", "amount": 40000}));
            // a loan and its repayment (debts): money that changed hands, not spending or income
            m.insert("d1_0".into(), json!({"type": "out", "amount": 500000, "cat": "Pinjaman", "at": "2026-11-05", "debt": "d1"}));
            m.insert("d1_p1".into(), json!({"type": "in", "amount": 200000, "cat": "Pinjaman", "at": "2026-11-06", "debt": "d1/p1"}));
        }
        let r = v(run(&cfg, &srv, &h, &json!({"action": "summary"})));
        assert_eq!((r["from"].as_str(), r["to"].as_str()), (Some("2026-11-01"), Some("2026-11-17")));
        assert_eq!((r["income"].as_u64(), r["spending"].as_u64(), r["net"].as_i64()), (Some(100000), Some(50000), Some(50000)));
        assert_eq!(r["spending_by_category"], json!({"Makan & Minum": 50000}));
        assert_eq!(r["budgets"], json!([{"cat": "Makan & Minum", "budget": 40000, "spent": 50000}]));
        let l = v(run(&cfg, &srv, &h, &json!({"action": "list", "from": "2026-10-01"})));
        assert_eq!(l["count"], 6, "loan records are listed, only left out of the totals");
        assert_eq!(l["records"][0]["id"], "t2", "newest first");
    }

    #[test]
    fn update_category_remembers_merchant() {
        let (cfg, srv, h) = setup();
        srv.0.lock().unwrap().insert("t1".into(), json!({"type": "out", "amount": 50000, "cat": "Lainnya", "merchant": "Shopee Pay Later", "at": "2026-11-01"}));
        let r = v(run(&cfg, &srv, &h, &json!({"action": "update", "id": "t1", "cat": "Cicilan & Utang"})));
        assert_eq!(r["updated"]["cat"], "Cicilan & Utang");
        assert_eq!(srv.0.lock().unwrap()["m_shopee-pay-later"], json!({"rule": true, "merchant": "Shopee Pay Later", "cat": "Cicilan & Utang"}));
        assert!(run(&cfg, &srv, &h, &json!({"action": "update", "id": "t1", "cat": "Gaji"})).is_err());
    }

    #[test]
    fn dates_are_checked_and_same_second_adds_keep_both() {
        let (cfg, srv, h) = setup();
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let r = v(run(json!({"action": "add", "amount": 18000, "note": "kopi", "at": "2026-11-4"})));
        assert_eq!(r["added"]["at"], "2026-11-04", "zero-padded");
        assert!(run(json!({"action": "add", "amount": 18000, "at": "kemarin"})).is_err(), "a day the app cannot place");
        v(run(json!({"action": "add", "amount": 18000, "note": "kopi"})));
        v(run(json!({"action": "add", "amount": 18000, "note": "kopi"})));
        assert_eq!(srv.0.lock().unwrap().len(), 3, "two coffees in one second are two records");
        let r = v(run(json!({"action": "add", "amount": 5000, "at": "2026-11-03T08:30"})));
        assert_eq!(r["added"]["at"], "2026-11-03T08:30");
    }

    /// Seen: a receipt already in Keuangan (photographed earlier) was recorded again from the screen.
    #[test]
    fn the_same_purchase_is_not_recorded_twice() {
        let (cfg, srv, h) = setup();
        let run = |a: Value| run(&cfg, &srv, &h, &a);
        let receipt = json!({"action": "add", "amount": 42500, "cat": "Belanja Harian", "merchant": "Laskar Buah Nganjuk 1", "at": "2026-11-25"});
        v(run(receipt.clone()));
        let r = v(run(json!({"action": "add", "amount": 42500, "cat": "Belanja Harian", "merchant": "laskar buah nganjuk 1", "at": "2026-11-25"})));
        assert_eq!(r["sudah_ada"]["amount"], 42500, "told, not added: {r}");
        assert!(r.get("added").is_none());
        assert_eq!(srv.0.lock().unwrap().len(), 1);
        // a second purchase the user says is a new one
        let mut again = receipt.clone();
        again["ulang"] = json!(true);
        assert!(v(run(again)).get("added").is_some());
        // another day or another amount is another purchase
        v(run(json!({"action": "add", "amount": 42500, "cat": "Belanja Harian", "merchant": "Laskar Buah Nganjuk 1", "at": "2026-11-26"})));
        v(run(json!({"action": "add", "amount": 12000, "cat": "Belanja Harian", "merchant": "Laskar Buah Nganjuk 1", "at": "2026-11-25"})));
        assert_eq!(srv.0.lock().unwrap().len(), 4);
    }

    #[test]
    fn delete_by_id_and_budgets() {
        let (cfg, srv, h) = setup();
        srv.0.lock().unwrap().insert("t1".into(), json!({"type": "out", "amount": 1, "cat": "Lainnya", "at": "2026-11-01"}));
        v(run(&cfg, &srv, &h, &json!({"action": "delete", "id": "t1"})));
        assert!(run(&cfg, &srv, &h, &json!({"action": "delete", "id": "t1"})).is_err());
        v(run(&cfg, &srv, &h, &json!({"action": "budget", "cat": "Hiburan", "amount": 300000})));
        assert_eq!(srv.0.lock().unwrap()["budget_hiburan"]["amount"], 300000);
        v(run(&cfg, &srv, &h, &json!({"action": "budget", "cat": "Hiburan", "amount": 0})));
        assert!(srv.0.lock().unwrap().is_empty());
    }
}
