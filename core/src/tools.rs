//! The tools the model can call. Camera and lists run on the device itself; lookups go to the
//! internet; anything a phone or laptop offers comes in through `Host::extra_tools`.
use crate::config::Config;
use crate::net::{get_json, post_json};
use crate::{Host, Http};
use serde_json::{json, Value};

pub struct ToolOut {
    pub text: String,
    pub image: Option<Vec<u8>>,
    pub searches: u32,
}

impl ToolOut {
    fn text(text: impl Into<String>) -> Self {
        Self { text: text.into(), image: None, searches: 0 }
    }
}

pub fn specs(cfg: &Config, host: &dyn Host) -> Value {
    let f = |name: &str, desc: &str, params: Value| json!({"type": "function", "function": {"name": name, "description": desc, "parameters": params}});
    let q = |d: &str| json!({"type": "object", "properties": {"query": {"type": "string", "description": d}}, "required": ["query"]});
    let none = json!({"type": "object", "properties": {}});
    let mut cams = host.camera_sources();
    // the screen is not a camera: it gets its own tool, never a `sumber` choice
    let screen = cams.iter().any(|c| *c == "layar");
    cams.retain(|c| *c != "layar");
    // which camera, only where there is a choice (a computer with the glasses linked and a webcam)
    let cam_params = if cams.len() > 1 {
        json!({"type": "object", "properties": {"sumber": {"type": "string", "enum": cams,
            "description": "Kamera: 'kacamata' (default, yang dilihat pengguna) atau 'webcam' (kamera komputer, menghadap pengguna; hanya bila pengguna memintanya, mis. \"lihat aku\", \"pakai webcam\")."}}})
    } else {
        none.clone()
    };
    let mut v = vec![];
    if !cams.is_empty() {
        v.push(f("lihat_kamera", "Lihat foto kamera (1600x1200) yang diambil saat pengguna selesai bicara. Hanya untuk pertanyaan tentang benda/tulisan yang sedang ditunjukkan pengguna (\"ini apa\", \"baca/terjemahkan tulisan ini\"). Jangan dipakai untuk pertanyaan umum.", cam_params.clone()));
        v.push(f("ambil_foto", "Ambil foto saat pengguna selesai bicara dan SIMPAN ke kartu SD perangkat; fotonya juga dilampirkan. Pakai saat pengguna minta difoto/difotokan (\"foto ini\", \"fotoin\", \"jepret\").", cam_params));
    }
    if screen {
        v.push(f("lihat_layar", "Layar yang sedang dilihat pengguna: layar laptop saat tool ini dipanggil, atau layar HP saat pengguna memanggil Sora lewat gestur asisten. Untuk \"ini apa\", tulisan, error atau kode yang terlihat di layar.", none));
    }
    v.extend([
        f("cari_tempat", "Cari tempat di sekitar lokasi pengguna lewat OpenStreetMap.",
            q("Jenis tempat dalam bahasa Inggris, mis. 'cafe', 'mosque', 'pharmacy', 'fuel', 'restaurant', atau nama tempat.")),
        f("cari_web", "Cari informasi terkini di web.", q("Kata kunci pencarian.")),
        f("baca_halaman", "Baca seluruh teks sebuah halaman web dari link-nya (mis. link halaman yang sedang dilihat pengguna di layar HP), untuk meringkas atau menjawab tentang isinya.",
            json!({"type": "object", "properties": {"url": {"type": "string", "description": "Link http/https halaman."}}, "required": ["url"]})),
        crate::lists::spec(),
        f(crate::agent::END, "End the conversation when the user means to, in any language or wording (goodbye, that's all, udahan, matur nuwun wis, ciao). Then say a short goodbye. Sora goes back to waiting for its wake word; the mic stays on.", json!({"type": "object", "properties": {}})),
    ]);
    if crate::lists::notes_url(cfg).is_some() && host.reads_attachments() {
        v.push(crate::attachments::spec());
    }
    if crate::calendar::calendar_url(cfg).is_some() {
        v.push(crate::calendar::spec());
        v.push(crate::memos::spec());
        v.push(crate::finance::spec());
        v.push(crate::debts::spec());
        v.push(crate::sessions::spec());
    }
    v.extend(host.extra_tools());
    Value::Array(v)
}

/// A list item added or moved to a due time (not a date alone) also gets a calendar reminder then, when the calendar
/// is reachable; the reply says whether it did.
fn remind_due(cfg: &Config, http: &dyn Http, host: &dyn Host, args: &Value, out: String) -> String {
    let due = args["due"].as_str().unwrap_or("").trim();
    let act = args["action"].as_str().unwrap_or("");
    if !matches!(act, "add" | "update") || crate::calendar::calendar_url(cfg).is_none() {
        return out;
    }
    let mut reply: Value = serde_json::from_str(&out).unwrap_or(Value::Null);
    // (title, due) of every item this call gave a due time: the one `item`, or each task and subtask of `items`
    let mut ring: Vec<(Option<String>, String)> = vec![];
    if due.contains('T') {
        let title = args[if act == "add" { "item" } else { "new_text" }].as_str().filter(|t| !t.trim().is_empty());
        let title = title.map(str::to_string).or_else(|| reply["to"].as_str().map(|s| s.split(" (due").next().unwrap_or(s).to_string()));
        ring.push((title, due.to_string()));
    }
    if act == "add" {
        let tasks = args["items"].as_array().into_iter().flatten();
        for it in tasks.flat_map(|t| std::iter::once(t).chain(t["sub"].as_array().into_iter().flatten())) {
            let d = it["due"].as_str().unwrap_or("").trim();
            if d.contains('T') {
                ring.push((it["text"].as_str().map(|t| t.trim().to_string()), d.to_string()));
            }
        }
    }
    if ring.is_empty() {
        return out;
    }
    let ok = ring.into_iter().fold(true, |ok, (title, due)| {
        let set = title.is_some_and(|t| crate::calendar::run(cfg, http, host, &json!({"action": "remind", "title": t, "start": due})).is_ok());
        ok && set
    });
    reply["reminder"] = json!(ok);
    reply.to_string()
}

/// Lookups that only touch the network: safe to run side by side.
pub fn is_network(name: &str) -> bool {
    name == "cari_tempat" || name == "cari_web" || name == "baca_halaman"
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, name: &str, args: &Value) -> Result<ToolOut, String> {
    run_with(cfg, http, host, name, args, true)
}

/// `run`; without `remind`, a list item's due time sets no calendar reminder (a turn that read an attachment).
pub fn run_with(cfg: &Config, http: &dyn Http, host: &dyn Host, name: &str, args: &Value, remind: bool) -> Result<ToolOut, String> {
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    match name {
        "lihat_kamera" | "ambil_foto" => camera(host, name == "ambil_foto", &arg("sumber")),
        "lihat_layar" => camera(host, false, "layar"),
        "baca_halaman" => {
            let (judul, teks) = crate::page::read(http, &arg("url"))?;
            Ok(ToolOut::text(json!({"judul": judul, "teks": teks}).to_string()))
        }
        "cari_tempat" => {
            let at = host.location();
            // signed in: Google Places through the Sorarin server (photos, Maps links); its free quota spent or the
            // server unreachable: OpenStreetMap below
            if let Some(url) = crate::finance::finance_url(cfg).map(|_| format!("{}/places", crate::pairing::SERVER)) {
                let mut body = json!({"query": arg("query")});
                if let Some((lat, lon)) = at {
                    (body["lat"], body["lon"]) = (json!(lat), json!(lon));
                }
                match post_json(http, &url, &cfg.llm.key, &[], &body) {
                    Ok(v) if v["tempat"].as_array().is_some_and(|a| !a.is_empty()) => {
                        return Ok(ToolOut::text(v["tempat"].to_string()));
                    }
                    Ok(_) => {}
                    Err(e) => host.event(crate::Event::Log(format!("tempat lewat Google tidak bisa ({e}), pakai OpenStreetMap"))),
                }
            }
            // With a fix: a ~5 km box around the user; without: in the configured town (laptop), else as said.
            let (q, bbox) = match (at, &cfg.lokasi) {
                (Some((lat, lon)), _) => (arg("query"), Some(format!("{},{},{},{}", lon - 0.05, lat + 0.05, lon + 0.05, lat - 0.05))),
                (None, Some(town)) => (format!("{} in {town}", arg("query")), None),
                (None, None) => (arg("query"), None),
            };
            let mut params = vec![("q", q.as_str()), ("format", "jsonv2"), ("limit", "8")];
            if let Some(b) = &bbox {
                params.extend([("viewbox", b.as_str()), ("bounded", "1")]);
            }
            let v = get_json(http, "https://nominatim.openstreetmap.org/search", &params)?;
            let list: Vec<Value> = v
                .as_array()
                .into_iter()
                .flatten()
                .map(|p| {
                    json!({"nama": p["name"], "alamat": p["display_name"], "jenis": p["type"],
                        "maps": format!("https://www.openstreetmap.org/?mlat={}&mlon={}", p["lat"].as_str().unwrap_or(""), p["lon"].as_str().unwrap_or(""))})
                })
                .collect();
            Ok(ToolOut::text(if list.is_empty() { format!("Tidak ada hasil untuk \"{q}\".") } else { Value::Array(list).to_string() }))
        }
        "cari_web" => {
            // No `include_answer`: Tavily's own summary costs 2-4 s; our model summarises anyway (0.3 s without).
            let v = post_json(http, &format!("{}/search", cfg.tavily_url), &cfg.tavily, &[], &json!({"query": arg("query"), "max_results": 5}))?;
            let results: Vec<Value> = v["results"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|r| json!({"judul": r["title"], "url": r["url"], "isi": r["content"].as_str().unwrap_or("").chars().take(600).collect::<String>()}))
                .collect();
            Ok(ToolOut { text: json!({"hasil": results}).to_string(), image: None, searches: 1 })
        }
        "kalender" => crate::calendar::run(cfg, http, host, args).map(ToolOut::text),
        "catatan" => crate::memos::run(cfg, http, host, args).map(ToolOut::text),
        "keuangan" => crate::finance::run(cfg, http, host, args).map(ToolOut::text),
        "hutang" => crate::debts::run(cfg, http, host, args).map(ToolOut::text),
        crate::attachments::TOOL => crate::attachments::run(cfg, http, host, args),
        "daftar" => {
            let url = crate::lists::notes_url(cfg);
            let sync = url.as_deref().map(|url| crate::lists::NotesSync { http, url, key: &cfg.llm.key });
            let out = crate::lists::run_args(sync, host, args)?;
            Ok(ToolOut::text(if remind { remind_due(cfg, http, host, args, out) } else { out }))
        }
        _ => host.run_extra(name, args).map(ToolOut::text),
    }
}

/// The frame pinned when the request ended (for ambil_foto also saved to the SD card).
/// `source` "" = the device's first camera.
fn camera(host: &dyn Host, save: bool, source: &str) -> Result<ToolOut, String> {
    let cams = host.camera_sources();
    let source = if source.is_empty() { *cams.first().ok_or("perangkat ini tidak punya kamera")? } else { source };
    if !cams.contains(&source) {
        return Err(format!("kamera {source} tidak ada di perangkat ini (ada: {})", cams.join(", ")));
    }
    let name = save.then(|| host.now().map(|(t, o, z)| crate::time::format(t, o, &z, "IMG_%Y%m%d_%H%M%S.jpg")).unwrap_or_else(|| "IMG.jpg".into()));
    let (jpeg, saved) = host.photo_from(name, source)?;
    if jpeg.is_empty() {
        return Err("foto dari saat itu tidak tersedia (kamera belum siap)".into());
    }
    let text = if source == "layar" {
        "Tangkapan layar dilampirkan di pesan berikutnya.".to_string()
    } else {
        match saved {
            None => "Foto berhasil diambil dan dilampirkan di pesan berikutnya.".to_string(),
            Some(Ok(path)) => format!("Foto tersimpan di kartu SD ({path}) dan dilampirkan di pesan berikutnya."),
            Some(Err(e)) => format!("Foto berhasil diambil tapi GAGAL disimpan ke kartu SD: {e}. Foto dilampirkan di pesan berikutnya."),
        }
    };
    Ok(ToolOut { text, image: Some(jpeg), searches: 0 })
}

/// Named lists kept on the device itself, so they work without a phone.
#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::{Event, Photo};
    use std::collections::HashMap;
    use std::sync::Mutex;

    #[derive(Default)]
    pub struct FakeHost {
        pub kv: Mutex<HashMap<String, String>>,
        pub events: Mutex<Vec<Event>>,
        /// None = the default sources (glasses only).
        pub cams: Option<Vec<&'static str>>,
        pub shot_from: Mutex<Vec<String>>,
        /// A phone or computer (reads attachments), not the glasses.
        pub reader: bool,
        /// The user's position, None = unknown.
        pub at: Option<(f64, f64)>,
    }

    impl Host for FakeHost {
        fn event(&self, e: Event) {
            self.events.lock().unwrap().push(e);
        }
        fn cancelled(&self) -> bool {
            false
        }
        fn photo(&self, save: Option<String>) -> Result<Photo, String> {
            Ok((vec![0xff, 0xd8], save.map(|n| Ok(format!("/sdcard/DCIM/{n}")))))
        }
        fn camera_sources(&self) -> Vec<&'static str> {
            self.cams.clone().unwrap_or_else(|| vec!["kacamata"])
        }
        fn location(&self) -> Option<(f64, f64)> {
            self.at
        }
        fn photo_from(&self, save: Option<String>, source: &str) -> Result<Photo, String> {
            self.shot_from.lock().unwrap().push(source.into());
            self.photo(save)
        }
        fn sysinfo(&self) -> String {
            "tes".into()
        }
        fn now(&self) -> Option<(i64, i32, String)> {
            Some((1_794_860_122, 7 * 3600, "WIB".into()))
        }
        fn load(&self, key: &str) -> Option<String> {
            self.kv.lock().unwrap().get(key).cloned()
        }
        fn store(&self, key: &str, value: &str) -> Result<(), String> {
            self.kv.lock().unwrap().insert(key.into(), value.into());
            Ok(())
        }
        fn reads_attachments(&self) -> bool {
            self.reader
        }
    }

    fn tool_names(h: &FakeHost) -> Vec<String> {
        specs(&own_keys(), h).as_array().unwrap().iter().map(|t| t["function"]["name"].as_str().unwrap().to_string()).collect()
    }

    #[test]
    fn camera_tools_absent_without_sources() {
        let h = FakeHost { cams: Some(vec![]), ..Default::default() };
        let names = tool_names(&h);
        assert!(!names.contains(&"lihat_kamera".to_string()) && !names.contains(&"ambil_foto".to_string()));
        assert!(names.contains(&"cari_web".to_string()));
    }

    #[test]
    fn sumber_param_only_with_two_sources() {
        let param = |h: &FakeHost| specs(&own_keys(), h)[0]["function"]["parameters"]["properties"]["sumber"].clone();
        assert!(param(&FakeHost::default()).is_null());
        let two = FakeHost { cams: Some(vec!["kacamata", "webcam"]), ..Default::default() };
        assert_eq!(param(&two)["enum"], json!(["kacamata", "webcam"]));
    }

    #[test]
    fn photo_from_routes_source() {
        let h = FakeHost { cams: Some(vec!["kacamata", "webcam"]), ..Default::default() };
        camera(&h, false, "webcam").unwrap();
        camera(&h, false, "").unwrap(); // no choice made: the first (the glasses)
        assert!(camera(&h, false, "kaca").is_err()); // a source this device does not have
        // a webcam alone is the default
        let w = FakeHost { cams: Some(vec!["webcam"]), ..Default::default() };
        camera(&w, true, "").unwrap();
        assert_eq!(*h.shot_from.lock().unwrap(), ["webcam", "kacamata"]);
        assert_eq!(*w.shot_from.lock().unwrap(), ["webcam"]);
    }

    #[test]
    fn screen_is_its_own_tool_not_a_camera() {
        let h = FakeHost { cams: Some(vec!["kacamata", "webcam", "layar"]), ..Default::default() };
        let s = specs(&own_keys(), &h);
        let names: Vec<&str> = s.as_array().unwrap().iter().map(|t| t["function"]["name"].as_str().unwrap()).collect();
        assert!(names.contains(&"lihat_layar"));
        let kamera = s.as_array().unwrap().iter().find(|t| t["function"]["name"] == "lihat_kamera").unwrap();
        assert_eq!(kamera["function"]["parameters"]["properties"]["sumber"]["enum"], json!(["kacamata", "webcam"]));
        assert_eq!(camera(&h, false, "layar").unwrap().text, "Tangkapan layar dilampirkan di pesan berikutnya.");
        assert_eq!(*h.shot_from.lock().unwrap(), ["layar"]);
        // a glasses-only or webcam-only desktop has no screen tool
        for cams in [vec!["kacamata"], vec!["webcam"], vec![]] {
            assert!(!tool_names(&FakeHost { cams: Some(cams), ..Default::default() }).contains(&"lihat_layar".to_string()));
        }
    }

    #[test]
    fn photo_saves_with_local_time_name() {
        let out = camera(&FakeHost::default(), true, "").unwrap();
        assert!(out.text.contains("/sdcard/DCIM/IMG_20261117_031522.jpg"), "{}", out.text);
        assert!(out.image.is_some());
    }

    /// The Sorarin server for `/notes` and `/calendar/events`: records "METHOD url".
    #[derive(Default)]
    struct Srv(Mutex<Vec<String>>);

    impl Http for Srv {
        fn send(&self, method: &str, url: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            self.0.lock().unwrap().push(format!("{method} {url} {}", String::from_utf8_lossy(body)));
            let reply = if url.ends_with("/notes") { json!({}) } else { json!({"id": "e9", "summary": "x"}) };
            Ok((200, reply.to_string().into_bytes()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn a_due_time_on_a_list_item_also_reminds() {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let (srv, h) = (Srv::default(), FakeHost::default());
        let out = run(&cfg, &srv, &h, "daftar", &json!({"action": "add", "list": "todo", "item": "bayar listrik", "due": "2026-11-25T09:00"})).unwrap();
        let r: Value = serde_json::from_str(&out.text).unwrap();
        assert_eq!(r["reminder"], json!(true));
        let cal: Vec<String> = srv.0.lock().unwrap().iter().filter(|l| l.contains("/calendar/events")).cloned().collect();
        assert_eq!(cal.len(), 1);
        assert!(cal[0].starts_with("POST ") && cal[0].contains("bayar listrik") && cal[0].contains("2026-11-25T09:00:00+07:00"), "{}", cal[0]);
        // a date alone is a deadline, not a moment to ring at
        let out = run(&cfg, &srv, &h, "daftar", &json!({"action": "add", "list": "todo", "item": "pajak", "due": "2026-12-31"})).unwrap();
        assert!(!out.text.contains("reminder"));
        // a whole plan: every step with a due time rings, subtasks too
        srv.0.lock().unwrap().clear();
        let plan = json!({"action": "add", "list": "pindahan", "items": [
            {"text": "Sewa truk", "due": "2026-11-28T08:00"},
            {"text": "Kemas", "due": "2026-11-27", "sub": [{"text": "Kemas dapur", "due": "2026-11-27T19:00"}]}
        ]});
        let out = run(&cfg, &srv, &h, "daftar", &plan).unwrap();
        assert!(out.text.contains("\"reminder\":true"), "{}", out.text);
        let cal: Vec<String> = srv.0.lock().unwrap().iter().filter(|l| l.contains("/calendar/events")).cloned().collect();
        assert_eq!(cal.len(), 2, "{cal:?}");
        assert!(cal[0].contains("Sewa truk") && cal[1].contains("Kemas dapur"));
    }

    /// OpenStreetMap search: records each URL asked for.
    #[derive(Default)]
    struct Osm(Mutex<Vec<String>>);

    impl Http for Osm {
        fn send(&self, _: &str, url: &str, _: &[(&str, &str)], _: &[u8]) -> Result<(u16, Vec<u8>), String> {
            self.0.lock().unwrap().push(url.into());
            Ok((200, b"[]".to_vec()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn places_are_searched_around_the_user_or_as_said() {
        let mut cfg = own_keys();
        cfg.lokasi = None;
        let osm = Osm::default();
        let last = || osm.0.lock().unwrap().last().cloned().unwrap();
        let here = FakeHost { at: Some((-6.9, 107.6)), ..Default::default() };
        run(&cfg, &osm, &here, "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(last().contains("q=kafe&") && last().contains("bounded=1"), "{}", last());
        run(&cfg, &osm, &FakeHost::default(), "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(last().contains("q=kafe&") && !last().contains("bounded"), "no fix: the query as said, no town added: {}", last());
        cfg.lokasi = Some("Malang".into());
        run(&cfg, &osm, &FakeHost::default(), "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(last().contains("Malang"), "a configured town (laptop) still helps: {}", last());
    }

    /// The Sorarin server's /places (Google, with photos), or failing; OpenStreetMap otherwise.
    struct Places(bool, Mutex<Vec<String>>);
    impl Http for Places {
        fn send(&self, _: &str, url: &str, _: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
            self.1.lock().unwrap().push(format!("{url} {}", String::from_utf8_lossy(body)));
            if url.ends_with("/places") {
                return if self.0 {
                    Ok((200, json!({"tempat": [{"nama": "Kopi Kenangan", "foto": "https://lh3.googleusercontent.com/p"}]}).to_string().into_bytes()))
                } else {
                    Ok((429, br#"{"error":"kuota gratis bulan ini habis"}"#.to_vec()))
                };
            }
            Ok((200, br#"[{"name":"Warung","display_name":"Jl. A","type":"cafe","lat":"1","lon":"2"}]"#.to_vec()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn signed_in_places_come_with_photos_and_fall_back_to_osm() {
        let mut cfg = own_keys();
        cfg.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        let here = FakeHost { at: Some((-7.6, 111.9)), ..Default::default() };
        let net = Places(true, Default::default());
        let out = run(&cfg, &net, &here, "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(out.text.contains("googleusercontent"), "{}", out.text);
        assert!(net.1.lock().unwrap()[0].contains("\"lat\":-7.6"), "searched around the user");
        let spent = Places(false, Default::default());
        let out = run(&cfg, &spent, &here, "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(out.text.contains("Warung"), "the free quota spent: OpenStreetMap: {}", out.text);
        let osm = Osm::default();
        run(&own_keys(), &osm, &here, "cari_tempat", &json!({"query": "kafe"})).unwrap();
        assert!(osm.0.lock().unwrap().iter().all(|u| !u.contains("/places")), "own keys: never the server");
    }

    /// A device with its own provider keys (not the Sorarin server).
    pub fn own_keys() -> Config {
        crate::config::parse_config(
            "LLM_PROVIDER=OPENROUTER\nOPENROUTER_BASE_URL=https://x\nOPENROUTER_API_KEY=k\nOPENROUTER_MODEL=m\nTAVILY_API_KEY=t\n\
             LOKASI=a\nWAKE_WORD=w\nSTT_PROVIDER=GROQ\nGROQ_BASE_URL=https://g\nGROQ_API_KEY=k\nGROQ_STT_MODEL=s\n",
        )
        .unwrap()
    }

    #[test]
    fn tool_specs() {
        let names = |c: &Config| -> Vec<String> {
            specs(c, &FakeHost::default()).as_array().unwrap().iter().map(|f| f["function"]["name"].as_str().unwrap().to_string()).collect()
        };
        assert_eq!(names(&own_keys()), ["lihat_kamera", "ambil_foto", "cari_tempat", "cari_web", "baca_halaman", "daftar", "akhiri_percakapan"]);
        let mut signed_in = own_keys();
        signed_in.llm.url = format!("{}/v1/openrouter", crate::pairing::SERVER);
        assert_eq!(names(&signed_in)[7..], ["kalender", "catatan", "keuangan", "hutang", "sesi_lama"], "calendar, notes and money only through the Sorarin server");
        let phone = |c: &Config| -> Vec<String> {
            let h = FakeHost { reader: true, ..Default::default() };
            specs(c, &h).as_array().unwrap().iter().map(|f| f["function"]["name"].as_str().unwrap().to_string()).collect()
        };
        assert!(phone(&signed_in).contains(&"baca_lampiran".to_string()), "a signed-in phone reads attachments");
        assert!(!phone(&own_keys()).contains(&"baca_lampiran".to_string()), "attachments live on the Sorarin server");
        assert!(!names(&signed_in).contains(&"baca_lampiran".to_string()), "not on the glasses");
    }
}
