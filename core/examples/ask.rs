//! Headless agent check against the real providers in `.env`: `cargo run -p sora-core --example ask -- "jam berapa sekarang?"`
//! Runs the same code the glasses and apps use; the camera returns a test photo if one is passed with `--photo file.jpg`.
use std::io::BufRead;
use std::sync::Mutex;
use sora_core::{Agent, Event, Host, Http, Photo};

struct H {
    photo: Option<Vec<u8>>,
    kv: Mutex<std::collections::HashMap<String, String>>,
}

impl Host for H {
    fn event(&self, e: Event) {
        match e {
            Event::Photo(j) => println!("  [foto {} KB]", j.len() / 1024),
            e => println!("  {e:?}"),
        }
    }
    fn cancelled(&self) -> bool {
        false
    }
    fn photo(&self, save: Option<String>) -> Result<Photo, String> {
        let j = self.photo.clone().ok_or("tidak ada foto (pakai --photo)")?;
        Ok((j, save.map(|n| Ok(format!("(tes) {n}")))))
    }
    fn sysinfo(&self) -> String {
        "perangkat: tes CLI".into()
    }
    fn now(&self) -> Option<(i64, i32, String)> {
        let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.as_secs() as i64;
        Some((t, 7 * 3600, "WIB".into()))
    }
    fn load(&self, k: &str) -> Option<String> {
        self.kv.lock().unwrap().get(k).cloned()
    }
    fn store(&self, k: &str, v: &str) -> Result<(), String> {
        self.kv.lock().unwrap().insert(k.into(), v.into());
        Ok(())
    }
}

struct U(ureq::Agent);

impl U {
    fn req(&self, m: &str, url: &str, hs: &[(&str, &str)], body: &[u8]) -> Result<ureq::http::Response<ureq::Body>, String> {
        let r = if m == "GET" {
            let mut q = self.0.get(url);
            for (k, v) in hs {
                q = q.header(*k, *v);
            }
            q.call()
        } else {
            let mut q = self.0.post(url);
            for (k, v) in hs {
                q = q.header(*k, *v);
            }
            q.send(body)
        };
        r.map_err(|e| e.to_string())
    }
}

impl Http for U {
    fn send(&self, m: &str, url: &str, hs: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
        let mut r = self.req(m, url, hs, body)?;
        let s = r.status().as_u16();
        Ok((s, r.body_mut().with_config().limit(20 << 20).read_to_vec().map_err(|e| e.to_string())?))
    }
    fn stream_lines(&self, url: &str, hs: &[(&str, &str)], body: &[u8], line: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
        let mut r = self.req("POST", url, hs, body)?;
        let s = r.status().as_u16();
        for l in std::io::BufReader::new(r.body_mut().as_reader()).lines() {
            if !line(&l.map_err(|e| e.to_string())?) {
                break;
            }
        }
        Ok(s)
    }
}

fn main() {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let photo = args.iter().position(|a| a == "--photo").map(|i| {
        args.remove(i);
        std::fs::read(args.remove(i)).expect("read photo")
    });
    let env = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../.env")).unwrap_or_default();
    let cfg = sora_core::parse_config(&env).unwrap_or_else(|m| panic!(".env kurang: {m:?}"));
    let http = U(ureq::Agent::config_builder().http_status_as_error(false).build().into());
    let host = H { photo, kv: Default::default() };
    let mut agent = Agent::new(cfg);
    for q in args {
        println!("> {q}");
        let t0 = std::time::Instant::now();
        let r = agent.ask(&http, &host, q, &mut |l| println!("  (diucapkan duluan) {l}"));
        println!("= {:?}  [{:.1} s]\n", r, t0.elapsed().as_secs_f32());
    }
}
