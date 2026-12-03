//! Debts between the user and other people (`hutang`): who owes whom, payments in parts, what is left
//! (specs/006-debts). Kept in the same sealed `/finance` map as the money records: a debt holds its payments, and
//! every loan and payment has a mirror money record in the "Pinjaman" category (skipped by every summary), written
//! in the same request so nothing is half saved.
use crate::config::Config;
use crate::finance::{call, finance_url, norm_day, LOAN_CAT};
use crate::{Host, Http};
use serde_json::{json, Map, Value};

pub fn spec() -> Value {
    let s = |d: &str| json!({"type": "string", "description": d});
    json!({"type": "function", "function": {"name": "hutang",
        "description": "Debts between the user and other people: who owes whom, payments, what is left. add records \
            a loan (\"Budi pinjam 500rb\" = piutang, Budi owes the user; \"aku pinjam 1 juta ke Sinta\" = hutang, the \
            user owes Sinta); pay records a payment on a debt; settle marks it paid off; list shows open debts with \
            totals (\"siapa aja yang masih utang ke aku?\"); update changes a due date, note, amount or name; delete \
            removes a debt the user says was a mistake. Money in and out is recorded automatically: do not also call \
            keuangan. Ask the user when the person, the direction or the amount is unclear.",
        "parameters": {"type": "object", "properties": {
            "action": {"type": "string", "enum": ["add", "pay", "settle", "list", "update", "delete"]},
            "who": s("add: the person (required); pay/settle/update/delete: whose debt; list: only this person."),
            "dir": {"type": "string", "enum": ["piutang", "hutang"], "description": "add (required): piutang = they owe the user, hutang = the user owes them; pay/settle/list: narrows."},
            "amount": s("add/pay (required), update: the rupiah amount as the user said it, words kept: \"500rb\", \"500 juta\", \"1,5 miliar\", \"500 triliun\" (never count the zeros yourself)."),
            "at": s("add/pay: the day YYYY-MM-DD (default today)."),
            "due": s("add/update: the due date YYYY-MM-DD; \"\" removes it."),
            "note": s("add/update: what it was for, short."),
            "id": s("pay/settle/update/delete: the debt's id from list or from a `pilih` reply, when several match.")
        }, "required": ["action"]}}})
}

fn paid(d: &Value) -> u64 {
    d["pays"].as_array().into_iter().flatten().filter_map(|p| p["amount"].as_u64()).sum()
}

fn left(d: &Value) -> u64 {
    d["amount"].as_u64().unwrap_or(0).saturating_sub(paid(d))
}

fn brief(id: &str, d: &Value, today: &str) -> Value {
    let mut o = json!({"id": id, "who": d["who"], "dir": d["dir"], "amount": d["amount"], "left": left(d)});
    if let Some(due) = d["due"].as_str() {
        o["due"] = json!(due);
        if left(d) > 0 && due < today {
            o["late"] = json!(true);
        }
    }
    o
}

/// The debt and every mirror money record it implies (the loan, then each payment), as one `/finance` update.
fn entries(id: &str, d: &Value) -> Map<String, Value> {
    let who = d["who"].as_str().unwrap_or("");
    let lent = d["dir"] == "piutang";
    let mirror = |kind: &str, amount: &Value, at: &Value, note: String, link: String| {
        json!({"type": kind, "amount": amount, "cat": LOAN_CAT, "at": at, "merchant": who, "note": note, "debt": link, "src": "sora"})
    };
    let mut m = Map::new();
    m.insert(id.into(), d.clone());
    let (loan, back) = if lent { ("out", "in") } else { ("in", "out") };
    let note = if lent { format!("Pinjaman ke {who}") } else { format!("Pinjaman dari {who}") };
    m.insert(format!("{id}_0"), mirror(loan, &d["amount"], &d["at"], note, id.into()));
    for p in d["pays"].as_array().into_iter().flatten() {
        let pid = p["id"].as_str().unwrap_or("");
        let note = if lent { format!("{who} bayar pinjaman") } else { format!("Bayar pinjaman ke {who}") };
        m.insert(format!("{id}_{pid}"), mirror(back, &p["amount"], &p["at"], note, format!("{id}/{pid}")));
    }
    m
}

/// What is left in each direction once `update` is applied to `all`: every reply carries it, so Sora never adds up
/// the totals herself (seen: after a deletion she said Rp225.000 for Rp425.000).
fn totals(all: &Map<String, Value>, update: &Map<String, Value>) -> Value {
    let mut sum = [0u64; 2];
    let merged = all.iter().filter(|(k, _)| !update.contains_key(*k)).chain(update.iter());
    for (_, d) in merged.filter(|(_, d)| d["debt"] == true) {
        sum[usize::from(d["dir"] == "hutang")] += left(d);
    }
    json!({"piutang_total": sum[0], "hutang_total": sum[1]})
}

/// The ids of a debt's mirror records (to delete them with it).
fn mirror_ids(id: &str, d: &Value) -> Vec<String> {
    let mut v = vec![format!("{id}_0")];
    v.extend(d["pays"].as_array().into_iter().flatten().filter_map(|p| p["id"].as_str()).map(|p| format!("{id}_{p}")));
    v
}

/// The one debt meant: by `id`, else by name (exact first, then containing the words), narrowed by direction and,
/// for payments, to open debts. Several: the reply that asks the user (`Ok(Err(reply))`); none: an error.
fn find<'a>(all: &'a Map<String, Value>, args: &Value, open_only: bool, today: &str) -> Result<Result<(&'a String, &'a Value), String>, String> {
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_lowercase();
    let debts = || all.iter().filter(|(_, d)| d["debt"] == true);
    if !arg("id").is_empty() {
        let id = args["id"].as_str().unwrap_or("").trim();
        return debts().find(|(k, _)| k.as_str() == id).map(Ok).ok_or_else(|| format!("no debt \"{id}\"; use list for its id"));
    }
    let who = arg("who");
    if who.is_empty() {
        return Err("say whose debt (`who`) or its `id`".into());
    }
    let dir = arg("dir");
    let pool: Vec<_> = debts().filter(|(_, d)| (dir.is_empty() || d["dir"] == dir.as_str()) && (!open_only || left(d) > 0)).collect();
    let name = |d: &Value| d["who"].as_str().unwrap_or("").trim().to_lowercase();
    let mut hits: Vec<_> = pool.iter().filter(|(_, d)| name(d) == who).copied().collect();
    if hits.is_empty() {
        hits = pool.iter().filter(|(_, d)| name(d).contains(&who) || who.contains(&name(d))).copied().collect();
    }
    match hits.len() {
        1 => Ok(Ok(hits[0])),
        0 => Err(format!("Tidak ada {}hutang/piutang atas nama \"{}\". Bilang ke pengguna; jangan catat apa pun.", if open_only { "yang belum lunas " } else { "" }, args["who"].as_str().unwrap_or(""))),
        _ => Ok(Err(json!({
            "pilih": hits.iter().map(|(k, d)| brief(k, d, today)).collect::<Vec<_>>(),
            "catatan": "Ada lebih dari satu yang cocok. Tanya pengguna yang mana; jangan catat dulu."
        })
        .to_string())),
    }
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value) -> Result<String, String> {
    let url = finance_url(cfg).ok_or("debts work only when signed in to Sora (not with own API keys)")?;
    let key = &cfg.llm.key;
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let (now, offset) = host.now().map(|(t, o, _)| (t, o)).ok_or("the device clock is not set yet; try again in a moment")?;
    let today = crate::time::format(now, offset, "", "%Y-%m-%d");
    let put = |update: Map<String, Value>| call(http, &url, key, "PUT", Some(&Value::Object(update)));
    let day = |k: &str| -> Result<Option<String>, String> {
        match arg(k) {
            a if a.is_empty() => Ok(None),
            a => norm_day(&a).map(|d| Some(d[..10].to_string())).ok_or_else(|| format!("`{k}` \"{a}\" must be YYYY-MM-DD; work out the date yourself (today is {today})")),
        }
    };
    let amount = || crate::text::rupiah(&args["amount"]).filter(|a| *a > 0);
    let all = call(http, &url, key, "GET", None)?;
    match arg("action").as_str() {
        "add" => {
            let who = arg("who");
            if who.is_empty() || who.chars().count() > 60 {
                return Err("add needs the person's name (`who`)".into());
            }
            let dir = arg("dir");
            if dir != "piutang" && dir != "hutang" {
                return Err("add needs `dir`: piutang (they owe the user) or hutang (the user owes them); ask if unclear".into());
            }
            let amount = amount().ok_or("add needs a positive `amount` in rupiah; ask how much")?;
            let mut d = json!({"debt": true, "who": who, "dir": dir, "amount": amount, "at": day("at")?.unwrap_or(today.clone()), "pays": [], "updated": now.max(0)});
            if let Some(due) = day("due")? {
                d["due"] = json!(due);
            }
            if !arg("note").is_empty() {
                d["note"] = json!(arg("note").chars().take(200).collect::<String>());
            }
            let mut id = format!("d{}", now.max(0) * 1000);
            for n in 1.. {
                if !all.contains_key(&id) {
                    break;
                }
                id = format!("d{}_{n}", now.max(0) * 1000);
            }
            let update = entries(&id, &d);
            put(update.clone())?;
            Ok(json!({"added": brief(&id, &d, &today), "sisa_semua": totals(&all, &update)}).to_string())
        }
        "pay" | "settle" => {
            let (id, d) = match find(&all, args, true, &today)? {
                Ok(hit) => hit,
                Err(ask) => return Ok(ask),
            };
            let rest = left(d);
            let pay = if arg("action") == "settle" { rest } else { amount().ok_or("pay needs a positive `amount` in rupiah")? };
            if pay > rest {
                return Err(format!("Pembayaran Rp{pay} lebih besar dari sisanya (Rp{rest}). Bilang ke pengguna; jangan catat."));
            }
            let mut d = d.clone();
            let mut pid = format!("p{}", now.max(0) * 1000);
            let taken = |p: &str| d["pays"].as_array().into_iter().flatten().any(|x| x["id"] == p);
            for n in 1.. {
                if !taken(&pid) {
                    break;
                }
                pid = format!("p{}_{n}", now.max(0) * 1000);
            }
            d["pays"].as_array_mut().ok_or("broken debt record")?.push(json!({"id": pid, "amount": pay, "at": day("at")?.unwrap_or(today.clone())}));
            d["updated"] = json!(now.max(0));
            let update = entries(id, &d);
            put(update.clone())?;
            let mut r = json!({"paid": pay, "who": d["who"], "dir": d["dir"], "left": left(&d), "sisa_semua": totals(&all, &update)});
            if left(&d) == 0 {
                r["lunas"] = json!(true);
            }
            Ok(r.to_string())
        }
        "list" => {
            let (dir, who) = (arg("dir"), arg("who").to_lowercase());
            let mut open: Vec<(&String, &Value)> = all
                .iter()
                .filter(|(_, d)| d["debt"] == true && left(d) > 0)
                .filter(|(_, d)| dir.is_empty() || d["dir"] == dir.as_str())
                .filter(|(_, d)| who.is_empty() || d["who"].as_str().unwrap_or("").to_lowercase().contains(&who))
                .collect();
            open.sort_by(|a, b| a.1["due"].as_str().unwrap_or("9999").cmp(b.1["due"].as_str().unwrap_or("9999")).then(a.1["at"].as_str().cmp(&b.1["at"].as_str())));
            let total = |k: &str| open.iter().filter(|(_, d)| d["dir"] == k).map(|(_, d)| left(d)).sum::<u64>();
            Ok(json!({
                "piutang_total": total("piutang"),
                "hutang_total": total("hutang"),
                "debts": open.iter().map(|(k, d)| brief(k, d, &today)).collect::<Vec<_>>()
            })
            .to_string())
        }
        "update" => {
            let (id, d) = match find(&all, args, false, &today)? {
                Ok(hit) => hit,
                Err(ask) => return Ok(ask),
            };
            let mut d = d.clone();
            let old = mirror_ids(id, &d);
            if let Some(a) = amount() {
                if a < paid(&d) {
                    return Err(format!("the amount cannot be less than what was already paid (Rp{})", paid(&d)));
                }
                d["amount"] = json!(a);
            }
            if args["due"].is_string() {
                match day("due")? {
                    Some(due) => d["due"] = json!(due),
                    None => {
                        d.as_object_mut().map(|o| o.remove("due"));
                    }
                }
            }
            if let Some(at) = day("at")? {
                d["at"] = json!(at);
            }
            if !arg("note").is_empty() {
                d["note"] = json!(arg("note").chars().take(200).collect::<String>());
            }
            d["updated"] = json!(now.max(0));
            let mut update = entries(id, &d);
            for k in old {
                update.entry(k).or_insert(Value::Null);
            }
            put(update.clone())?;
            Ok(json!({"updated": brief(id, &d, &today), "sisa_semua": totals(&all, &update)}).to_string())
        }
        "delete" => {
            let (id, d) = match find(&all, args, false, &today)? {
                Ok(hit) => hit,
                Err(ask) => return Ok(ask),
            };
            let mut update = Map::from_iter([(id.clone(), Value::Null)]);
            for k in mirror_ids(id, d) {
                update.insert(k, Value::Null);
            }
            put(update.clone())?;
            Ok(json!({"deleted": brief(id, d, &today), "sisa_semua": totals(&all, &update)}).to_string())
        }
        other => Err(format!("unknown action \"{other}\"")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tools::tests::{own_keys, FakeHost};
    use std::sync::Mutex;

    /// The server's `/finance`: merged per id, `null` deletes; counts the PUTs.
    #[derive(Default)]
    struct Fin(Mutex<(Map<String, Value>, u32)>);

    impl Http for Fin {
        fn send(&self, method: &str, _: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            let mut s = self.0.lock().unwrap();
            if method == "PUT" {
                s.1 += 1;
                let Value::Object(u) = serde_json::from_slice(body).unwrap() else { panic!() };
                for (k, v) in u {
                    if v.is_null() {
                        s.0.remove(&k);
                    } else {
                        s.0.insert(k, v);
                    }
                }
            }
            Ok((200, Value::Object(s.0.clone()).to_string().into_bytes()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    fn go(fin: &Fin, args: Value) -> Result<Value, String> {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        run(&cfg, fin, &FakeHost::default(), &args).map(|s| serde_json::from_str(&s).unwrap())
    }

    fn store(fin: &Fin) -> Map<String, Value> {
        fin.0.lock().unwrap().0.clone()
    }

    #[test]
    fn a_loan_and_its_payments_mirror_money_out_and_in() {
        let fin = Fin::default();
        let r = go(&fin, json!({"action": "add", "who": "Budi", "dir": "piutang", "amount": 500000, "due": "2026-12-15"})).unwrap();
        let id = r["added"]["id"].as_str().unwrap().to_string();
        let s = store(&fin);
        assert_eq!(s[&format!("{id}_0")]["type"], "out", "lending is money out");
        assert_eq!(s[&format!("{id}_0")]["cat"], LOAN_CAT);
        assert_eq!(s[&format!("{id}_0")]["amount"], 500000);

        let r = go(&fin, json!({"action": "pay", "who": "budi", "amount": 200000})).unwrap();
        assert_eq!((r["paid"].as_u64(), r["left"].as_u64()), (Some(200000), Some(300000)));
        let s = store(&fin);
        let back: Vec<_> = s.iter().filter(|(k, v)| k.starts_with(&format!("{id}_p")) && v["type"] == "in").collect();
        assert_eq!(back.len(), 1, "the payment is money in");
        assert_eq!(fin.0.lock().unwrap().1, 2, "one PUT per change");

        let e = go(&fin, json!({"action": "pay", "who": "Budi", "amount": 400000})).unwrap_err();
        assert!(e.contains("300000"), "says what is left: {e}");
        assert_eq!(fin.0.lock().unwrap().1, 2, "nothing written");

        let r = go(&fin, json!({"action": "settle", "who": "Budi"})).unwrap();
        assert_eq!(r["settled"].as_bool().or(r["lunas"].as_bool()), Some(true));
        assert_eq!(left(&store(&fin)[&id]), 0);

        let r = go(&fin, json!({"action": "delete", "who": "Budi"})).unwrap();
        assert!(store(&fin).is_empty(), "the debt and all its money records gone");
        assert_eq!(r["sisa_semua"], json!({"piutang_total": 0, "hutang_total": 0}));
    }

    #[test]
    fn a_debt_the_user_owes_mirrors_the_other_way_and_lists_with_totals() {
        let fin = Fin::default();
        go(&fin, json!({"action": "add", "who": "Sinta", "dir": "hutang", "amount": 1000000})).unwrap();
        go(&fin, json!({"action": "add", "who": "Budi", "dir": "piutang", "amount": 300000, "due": "2020-01-01"})).unwrap();
        let s = store(&fin);
        let sinta = s.iter().find(|(_, v)| v["debt"] == true && v["who"] == "Sinta").unwrap().0.clone();
        assert_eq!(s[&format!("{sinta}_0")]["type"], "in", "borrowing is money in");
        let r = go(&fin, json!({"action": "pay", "who": "Sinta", "amount": 250000})).unwrap();
        assert_eq!(r["sisa_semua"], json!({"piutang_total": 300000, "hutang_total": 750000}), "totals after the change");
        let p = store(&fin).into_iter().find(|(k, _)| k.starts_with(&format!("{sinta}_p"))).unwrap().1;
        assert_eq!(p["type"], "out", "paying back is money out");

        let l = go(&fin, json!({"action": "list"})).unwrap();
        assert_eq!((l["piutang_total"].as_u64(), l["hutang_total"].as_u64()), (Some(300000), Some(750000)));
        let budi = l["debts"].as_array().unwrap().iter().find(|d| d["who"] == "Budi").unwrap();
        assert_eq!(budi["late"], true, "past its due date");
        let only = go(&fin, json!({"action": "list", "dir": "piutang"})).unwrap();
        assert_eq!(only["debts"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn two_people_with_the_same_name_are_asked_about_and_unknown_names_write_nothing() {
        let fin = Fin::default();
        go(&fin, json!({"action": "add", "who": "Budi Santoso", "dir": "piutang", "amount": 100000})).unwrap();
        go(&fin, json!({"action": "add", "who": "Budi Hartono", "dir": "piutang", "amount": 200000})).unwrap();
        let puts = fin.0.lock().unwrap().1;
        let r = go(&fin, json!({"action": "pay", "who": "Budi", "amount": 50000})).unwrap();
        assert_eq!(r["pilih"].as_array().map(Vec::len), Some(2), "{r}");
        assert!(go(&fin, json!({"action": "pay", "who": "Rina", "amount": 50000})).is_err());
        assert_eq!(fin.0.lock().unwrap().1, puts, "nothing written");
        let r = go(&fin, json!({"action": "pay", "who": "budi santoso", "amount": 50000})).unwrap();
        assert_eq!(r["left"], 50000, "the exact name wins");
    }

    #[test]
    fn update_moves_the_due_date_and_the_amount_never_below_what_was_paid() {
        let fin = Fin::default();
        go(&fin, json!({"action": "add", "who": "Rina", "dir": "piutang", "amount": 150000, "due": "2026-12-01"})).unwrap();
        go(&fin, json!({"action": "pay", "who": "Rina", "amount": 100000})).unwrap();
        assert!(go(&fin, json!({"action": "update", "who": "Rina", "amount": 50000})).is_err());
        let r = go(&fin, json!({"action": "update", "who": "Rina", "due": "", "amount": 200000})).unwrap();
        assert!(r["updated"].get("due").is_none(), "due date removed");
        let s = store(&fin);
        let (id, _) = s.iter().find(|(_, v)| v["debt"] == true).unwrap();
        assert_eq!(s[&format!("{id}_0")]["amount"], 200000, "the loan's money record follows");
        assert!(go(&fin, json!({"action": "add", "who": "X", "dir": "piutang"})).is_err(), "no amount: ask");
        assert!(go(&fin, json!({"action": "add", "who": "X", "amount": 5})).is_err(), "no direction: ask");
        assert!(go(&fin, json!({"action": "add", "who": "X", "dir": "hutang", "amount": 5, "due": "besok"})).is_err());
    }
}
