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

pub fn specs(host: &dyn Host) -> Value {
    let f = |name: &str, desc: &str, params: Value| json!({"type": "function", "function": {"name": name, "description": desc, "parameters": params}});
    let q = |d: &str| json!({"type": "object", "properties": {"query": {"type": "string", "description": d}}, "required": ["query"]});
    let none = json!({"type": "object", "properties": {}});
    let mut v = vec![
        f("lihat_kamera", "Lihat foto kamera (1600x1200) yang diambil saat pengguna selesai bicara. Hanya untuk pertanyaan tentang benda/tulisan yang sedang ditunjukkan pengguna (\"ini apa\", \"baca/terjemahkan tulisan ini\"). Jangan dipakai untuk pertanyaan umum.", none.clone()),
        f("ambil_foto", "Ambil foto saat pengguna selesai bicara dan SIMPAN ke kartu SD perangkat; fotonya juga dilampirkan. Pakai saat pengguna minta difoto/difotokan (\"foto ini\", \"fotoin\", \"jepret\").", none),
        f("cari_tempat", "Cari tempat di sekitar lokasi pengguna lewat OpenStreetMap.",
            q("Jenis tempat dalam bahasa Inggris, mis. 'cafe', 'mosque', 'pharmacy', 'fuel', 'restaurant', atau nama tempat.")),
        f("cari_web", "Cari informasi terkini di web.", q("Kata kunci pencarian.")),
        f("daftar", "Kelola daftar milik pengguna yang tersimpan di perangkat (daftar belanja, catatan, to-do). Untuk \"masukin ini ke daftar belanja\" dengan benda di kamera: lihat_kamera dulu, lalu tambah nama bendanya.",
            json!({"type": "object", "properties": {
                "aksi": {"type": "string", "enum": ["tambah", "lihat", "hapus", "kosongkan"]},
                "nama": {"type": "string", "description": "Nama daftar, mis. 'belanja', 'catatan', 'todo'. Default 'belanja'."},
                "item": {"type": "string", "description": "Isi yang ditambah/dihapus (untuk tambah/hapus)."}
            }, "required": ["aksi"]})),
    ];
    v.extend(host.extra_tools());
    Value::Array(v)
}

/// Lookups that only touch the network: safe to run side by side.
pub fn is_network(name: &str) -> bool {
    name == "cari_tempat" || name == "cari_web"
}

pub fn run(cfg: &Config, http: &dyn Http, host: &dyn Host, name: &str, args: &Value) -> Result<ToolOut, String> {
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    match name {
        "lihat_kamera" | "ambil_foto" => camera(host, name == "ambil_foto"),
        "cari_tempat" => {
            // With GPS: search a ~5 km box around the user; without: in the configured town.
            let (q, bbox) = match host.location() {
                Some((lat, lon)) => (arg("query"), Some(format!("{},{},{},{}", lon - 0.05, lat + 0.05, lon + 0.05, lat - 0.05))),
                None => (format!("{} in {}", arg("query"), cfg.lokasi), None),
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
        "daftar" => list(host, &arg("aksi"), &arg("nama"), &arg("item")).map(ToolOut::text),
        _ => host.run_extra(name, args).map(ToolOut::text),
    }
}

/// The frame pinned when the request ended (for ambil_foto also saved to the SD card).
fn camera(host: &dyn Host, save: bool) -> Result<ToolOut, String> {
    let name = save.then(|| host.now().map(|(t, o, z)| crate::time::format(t, o, &z, "IMG_%Y%m%d_%H%M%S.jpg")).unwrap_or_else(|| "IMG.jpg".into()));
    let (jpeg, saved) = host.photo(name)?;
    if jpeg.is_empty() {
        return Err("foto dari saat itu tidak tersedia (kamera belum siap)".into());
    }
    let text = match saved {
        None => "Foto berhasil diambil dan dilampirkan di pesan berikutnya.".to_string(),
        Some(Ok(path)) => format!("Foto tersimpan di kartu SD ({path}) dan dilampirkan di pesan berikutnya."),
        Some(Err(e)) => format!("Foto berhasil diambil tapi GAGAL disimpan ke kartu SD: {e}. Foto dilampirkan di pesan berikutnya."),
    };
    Ok(ToolOut { text, image: Some(jpeg), searches: 0 })
}

/// Named lists kept on the device itself, so they work without a phone.
fn list(host: &dyn Host, aksi: &str, nama: &str, item: &str) -> Result<String, String> {
    let nama = if nama.is_empty() { "belanja".to_string() } else { nama.to_lowercase() };
    let key: String = format!("daftar_{nama}").chars().filter(|c| c.is_alphanumeric() || *c == '_').collect();
    let mut items: Vec<String> = host.load(&key).and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let reply = match aksi {
        "tambah" if !item.is_empty() => {
            items.push(item.to_string());
            format!("\"{item}\" ditambahkan ke daftar {nama}. Isi sekarang: {}", items.join(", "))
        }
        "hapus" => {
            let before = items.len();
            let low = item.to_lowercase();
            items.retain(|i| !i.to_lowercase().contains(&low) || low.is_empty());
            if items.len() == before { format!("\"{item}\" tidak ada di daftar {nama}.") } else { format!("\"{item}\" dihapus dari daftar {nama}.") }
        }
        "kosongkan" => {
            items.clear();
            format!("Daftar {nama} dikosongkan.")
        }
        "lihat" => {
            return Ok(if items.is_empty() { format!("Daftar {nama} kosong.") } else { format!("Daftar {nama}: {}", items.join(", ")) });
        }
        _ => return Err("aksi daftar harus tambah/lihat/hapus/kosongkan (tambah butuh item)".into()),
    };
    host.store(&key, &serde_json::to_string(&items).unwrap_or_default())?;
    Ok(reply)
}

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
    }

    #[test]
    fn lists_persist_through_the_host() {
        let h = FakeHost::default();
        assert_eq!(list(&h, "lihat", "", "").unwrap(), "Daftar belanja kosong.");
        list(&h, "tambah", "Belanja", "susu").unwrap();
        list(&h, "tambah", "belanja", "Telur ayam").unwrap();
        assert_eq!(list(&h, "lihat", "belanja", "").unwrap(), "Daftar belanja: susu, Telur ayam");
        assert!(list(&h, "hapus", "belanja", "telur").unwrap().contains("dihapus"));
        assert_eq!(list(&h, "lihat", "belanja", "").unwrap(), "Daftar belanja: susu");
        assert!(list(&h, "tambah", "belanja", "").is_err());
        assert_eq!(h.kv.lock().unwrap()["daftar_belanja"], "[\"susu\"]");
    }

    #[test]
    fn photo_saves_with_local_time_name() {
        let out = camera(&FakeHost::default(), true).unwrap();
        assert!(out.text.contains("/sdcard/DCIM/IMG_20261117_031522.jpg"), "{}", out.text);
        assert!(out.image.is_some());
    }

    #[test]
    fn tool_specs() {
        let names: Vec<String> =
            specs(&FakeHost::default()).as_array().unwrap().iter().map(|f| f["function"]["name"].as_str().unwrap().to_string()).collect();
        assert_eq!(names, ["lihat_kamera", "ambil_foto", "cari_tempat", "cari_web", "daftar"]);
    }
}
