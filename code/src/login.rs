//! Signing the terminal in: the phone's QR approval, then the token file (owner-only).
use crate::qr;
use serde_json::Value;
use sora_core::Http;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// The payload inside the QR, as the phone's approve screen reads it (app/lib/features/auth/data/auth_repository.dart).
pub const QR_PREFIX: &str = "sorarin-login:";

/// What a signed-in computer keeps between runs. The token is a secret: never printed, never an argument.
#[derive(Clone)]
pub struct Saved {
    pub token: String,
    pub computer_id: String,
    pub server: String,
}

/// The saved sign-in, if this computer has one.
pub fn load_saved() -> Option<Saved> {
    load_saved_from(&path()?)
}

/// Prints the QR sign-in flow, waits for the phone's approval, registers this computer and saves the token.
pub fn sign_in(server: &str, http: &dyn Http) -> Result<Saved, String> {
    let server = server.trim_end_matches('/');
    let (status, body) = http
        .send(
            "POST",
            &format!("{server}/auth/qr"),
            &[("User-Agent", sora_core::net::UA)],
            b"",
        )
        .map_err(|_| unreachable_text())?;
    if status != 200 {
        return Err("Kode masuk belum bisa dibuat. Coba lagi nanti.".into());
    }
    let reply: Value = serde_json::from_slice(&body).map_err(|_| bad_reply())?;
    let code = reply["code"].as_str().ok_or_else(bad_reply)?;
    let secret = reply["secret"].as_str().ok_or_else(bad_reply)?;
    let expires_in = reply["expires_in"].as_u64().unwrap_or(300);

    println!("Buka app Sora di HP, pilih Masuk di komputer, lalu pindai atau ketik kode: {code}");
    let symbol = qr::encode(&format!("{QR_PREFIX}{code}"))
        .ok_or("Kodenya kepanjangan buat ditampilkan.".to_string())?;
    print!("{}", qr::render(&symbol));

    let start = Instant::now();
    let token = loop {
        match poll_once(http, server, code, secret)? {
            Poll::Pending if start.elapsed().as_secs() < expires_in => {
                std::thread::sleep(Duration::from_secs(2))
            }
            Poll::Pending | Poll::Expired => return Err(expired_text()),
            Poll::Token(t) => break t,
        }
    };

    let computer_id = new_computer_id();
    register(http, server, &token, &computer_id)?;
    let saved = Saved {
        token,
        computer_id,
        server: server.to_string(),
    };
    save_saved(&saved)?;
    println!("Berhasil masuk.");
    Ok(saved)
}

/// Deletes the token file; the next run signs in again.
pub fn forget() {
    if let Some(p) = path() {
        let _ = fs::remove_file(p);
    }
}

/// One poll of GET /auth/qr/{code}: still waiting, approved, or run out.
enum Poll {
    Pending,
    Expired,
    Token(String),
}

fn poll_once(http: &dyn Http, server: &str, code: &str, secret: &str) -> Result<Poll, String> {
    let (status, body) = http
        .send(
            "GET",
            &format!("{server}/auth/qr/{code}"),
            &[("x-qr-secret", secret), ("User-Agent", sora_core::net::UA)],
            b"",
        )
        .map_err(|_| unreachable_text())?;
    match status {
        202 => Ok(Poll::Pending),
        410 => Ok(Poll::Expired),
        200 => {
            let reply: Value = serde_json::from_slice(&body).map_err(|_| bad_reply())?;
            reply["token"]
                .as_str()
                .map(|t| Poll::Token(t.to_string()))
                .ok_or_else(bad_reply)
        }
        _ => Err("Masuk belum berhasil. Coba lagi nanti.".into()),
    }
}

fn register(http: &dyn Http, server: &str, token: &str, computer_id: &str) -> Result<(), String> {
    let auth = format!("Bearer {token}");
    let body = serde_json::json!({ "id": computer_id, "name": host_name() });
    let (status, reply) = http
        .send(
            "POST",
            &format!("{server}/code/v1/computers"),
            &[
                ("Authorization", auth.as_str()),
                ("User-Agent", sora_core::net::UA),
                ("Content-Type", "application/json"),
            ],
            body.to_string().as_bytes(),
        )
        .map_err(|_| unreachable_text())?;
    if (200..300).contains(&status) {
        return Ok(());
    }
    let parsed: Value = serde_json::from_slice(&reply).unwrap_or(Value::Null);
    Err(parsed["error"]["message"]
        .as_str()
        .unwrap_or("Komputer ini belum bisa didaftarkan.")
        .to_string())
}

fn host_name() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .unwrap_or_else(|_| "komputer".to_string())
        .chars()
        .take(60)
        .collect()
}

/// 16 hex characters from the OS random source; an identifier, not a secret.
fn new_computer_id() -> String {
    use std::hash::{BuildHasher, Hasher};
    let mut h = std::collections::hash_map::RandomState::new().build_hasher();
    h.write_u128(
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos()),
    );
    format!("{:016x}", h.finish())
}

fn save_saved(saved: &Saved) -> Result<(), String> {
    let p = path().ok_or("Folder pengaturanmu tidak ditemukan.")?;
    let dir = p.parent().ok_or("Folder pengaturanmu tidak ditemukan.")?;
    fs::create_dir_all(dir).map_err(|_| "Gagal menyimpan data masuk.".to_string())?;
    let body = serde_json::json!({
        "token": saved.token,
        "computer_id": saved.computer_id,
        "server": saved.server,
    });
    write_private(&p, body.to_string().as_bytes())
        .map_err(|_| "Gagal menyimpan data masuk.".to_string())
}

fn load_saved_from(p: &Path) -> Option<Saved> {
    let reply: Value = serde_json::from_slice(&fs::read(p).ok()?).ok()?;
    Some(Saved {
        token: reply["token"].as_str()?.to_string(),
        computer_id: reply["computer_id"].as_str()?.to_string(),
        server: reply["server"].as_str()?.to_string(),
    })
}

fn path() -> Option<PathBuf> {
    Some(config_dir()?.join("sora").join("code.json"))
}

/// The user's config dir: APPDATA on Windows, XDG_CONFIG_HOME or ~/.config elsewhere.
pub(crate) fn config_dir() -> Option<PathBuf> {
    if let Some(d) = std::env::var_os("XDG_CONFIG_HOME").filter(|d| !d.is_empty()) {
        return Some(PathBuf::from(d));
    }
    if cfg!(windows) {
        return std::env::var_os("APPDATA").map(PathBuf::from);
    }
    std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config"))
}

/// Owner-only on Unix. shortcut: on Windows the file sits in the user's protected profile folder and inherits its
/// ACL (no explicit DACL is written); tighten it if other local users ever matter.
fn write_private(p: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let mut f = fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .open(p)?;
    f.write_all(bytes)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(p, fs::Permissions::from_mode(0o600))?;
    }
    Ok(())
}

fn expired_text() -> String {
    "Kodenya kedaluwarsa. Jalankan lagi.".to_string()
}

fn bad_reply() -> String {
    "Jawaban server tidak dikenali. Coba lagi nanti.".to_string()
}

fn unreachable_text() -> String {
    "Server Sora lagi nggak bisa dihubungi. Coba lagi nanti.".to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;
    use std::sync::Mutex;

    /// Answers the queued replies in order and records what was sent.
    struct Fake {
        replies: Mutex<VecDeque<(u16, &'static str)>>,
        seen: Mutex<Vec<String>>,
    }

    impl Fake {
        fn new(replies: Vec<(u16, &'static str)>) -> Self {
            Self {
                replies: Mutex::new(replies.into()),
                seen: Mutex::new(vec![]),
            }
        }
    }

    impl Http for Fake {
        fn send(
            &self,
            method: &str,
            url: &str,
            headers: &[(&str, &str)],
            _body: &[u8],
        ) -> Result<(u16, Vec<u8>), String> {
            let mut seen = self.seen.lock().unwrap();
            seen.push(format!(
                "{method} {url} {:?}",
                headers.iter().map(|(k, _)| *k).collect::<Vec<_>>()
            ));
            drop(seen);
            let (status, body) = self
                .replies
                .lock()
                .unwrap()
                .pop_front()
                .expect("a reply must be queued");
            Ok((status, body.as_bytes().to_vec()))
        }

        fn stream_lines(
            &self,
            _: &str,
            _: &[(&str, &str)],
            _: &[u8],
            _: &mut dyn FnMut(&str) -> bool,
        ) -> Result<u16, String> {
            unimplemented!("the CLI does not stream")
        }
    }

    #[test]
    fn poll_waits_then_gets_the_token() {
        let http = Fake::new(vec![(202, ""), (200, r#"{"token":"tok"}"#)]);
        assert!(matches!(
            poll_once(&http, "https://x", "c0de", "s3cret"),
            Ok(Poll::Pending)
        ));
        match poll_once(&http, "https://x", "c0de", "s3cret") {
            Ok(Poll::Token(t)) => assert_eq!(t, "tok"),
            _ => panic!("expected the token"),
        }
        let urls = http.seen.lock().unwrap().clone();
        assert_eq!(
            urls[0],
            "GET https://x/auth/qr/c0de [\"x-qr-secret\", \"User-Agent\"]"
        );
    }

    #[test]
    fn poll_reports_a_code_that_ran_out() {
        let http = Fake::new(vec![(410, "")]);
        assert!(matches!(
            poll_once(&http, "https://x", "c0de", "s3cret"),
            Ok(Poll::Expired)
        ));
    }

    #[test]
    fn saved_sign_in_survives_a_restart() {
        let dir = std::env::temp_dir().join(format!("sora-code-login-{}", std::process::id()));
        let p = dir.join("sora").join("code.json");
        fs::create_dir_all(p.parent().unwrap()).unwrap();
        let body = serde_json::json!({
            "token": "t", "computer_id": "0123456789abcdef", "server": "https://x",
        });
        write_private(&p, body.to_string().as_bytes()).unwrap();
        let back = load_saved_from(&p).unwrap();
        assert_eq!(
            (
                back.token.as_str(),
                back.computer_id.as_str(),
                back.server.as_str()
            ),
            ("t", "0123456789abcdef", "https://x")
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[cfg(unix)]
    #[test]
    fn the_token_file_is_owner_only() {
        use std::os::unix::fs::PermissionsExt;
        let dir = std::env::temp_dir().join(format!("sora-code-mode-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let p = dir.join("code.json");
        write_private(&p, b"{\"token\":\"t\"}").unwrap();
        assert_eq!(fs::metadata(&p).unwrap().permissions().mode() & 0o077, 0);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_computer_id_is_sixteen_hex() {
        let id = new_computer_id();
        assert_eq!(id.len(), 16);
        assert!(
            id.chars()
                .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        );
    }
}
