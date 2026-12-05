//! The OpenCode sidecar: find it, install the pinned release after checking its hash, and start it with the
//! injected config. Never --auto (the engine asks before shell commands and edits), never the token on a command line.
use crate::api;
use crate::config::engine_config;
use crate::login::{Saved, config_dir};
use serde_json::Value;
use sora_core::ureq_http::UreqHttp;
use std::path::PathBuf;
use std::process::Command;

/// The release the CLI may install. T002 fills version, URL and SHA-256 per OS; while any of them is empty the
/// installer refuses, so nothing is ever downloaded and run unverified.
pub struct Pinned {
    pub version: &'static str,
    pub windows: Asset,
    pub macos: Asset,
    pub linux: Asset,
}

/// Where that OS's build comes from and the SHA-256 of the exact file.
pub struct Asset {
    pub url: &'static str,
    pub sha256: &'static str,
}

pub const PINNED_OPENCODE: Pinned = Pinned {
    version: "",
    windows: Asset {
        url: "",
        sha256: "",
    },
    macos: Asset {
        url: "",
        sha256: "",
    },
    linux: Asset {
        url: "",
        sha256: "",
    },
};

/// The engine's inline-config mechanism. T002 proves the env var; if it differs, only this function changes.
fn config_env(cmd: &mut Command, config: &Value) {
    cmd.env("OPENCODE_CONFIG_CONTENT", config.to_string());
}

/// Finds opencode on PATH, else in the folder the CLI installs into.
pub fn find() -> Option<PathBuf> {
    let name = if cfg!(windows) {
        "opencode.exe"
    } else {
        "opencode"
    };
    if let Some(path) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&path) {
            let candidate = dir.join(name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    let installed = installed_path();
    installed.filter(|p| p.is_file())
}

/// Finds the engine, asking first before installing anything.
pub fn ensure() -> Result<PathBuf, String> {
    if let Some(path) = find() {
        return Ok(path);
    }
    if !ask_install() {
        return Err("Sora Code butuh OpenCode untuk jalan.".to_string());
    }
    install()
}

fn ask_install() -> bool {
    use std::io::Write;
    print!("Sora Code butuh OpenCode. Pasang sekarang? (y/n) ");
    let _ = std::io::stdout().flush();
    let mut line = String::new();
    std::io::stdin().read_line(&mut line).is_ok()
        && matches!(line.trim().to_lowercase().as_str(), "y" | "ya")
}

fn install() -> Result<PathBuf, String> {
    let asset = asset();
    if PINNED_OPENCODE.version.is_empty() || asset.url.is_empty() || asset.sha256.is_empty() {
        return Err("OpenCode belum bisa dipasang otomatis. Pasang OpenCode dulu, lalu jalankan sora code lagi.".to_string());
    }
    let bytes = download(asset.url)?;
    if !sha256_matches(&bytes, asset.sha256) {
        return Err(
            "Unduhan OpenCode rusak atau bukan berkas resminya. Coba lagi nanti.".to_string(),
        );
    }
    let dest = installed_path().ok_or("Folder pengaturanmu tidak ditemukan.".to_string())?;
    let dir = dest
        .parent()
        .ok_or("Folder pengaturanmu tidak ditemukan.".to_string())?;
    std::fs::create_dir_all(dir).map_err(|_| "OpenCode gagal disimpan.".to_string())?;
    std::fs::write(&dest, &bytes).map_err(|_| "OpenCode gagal disimpan.".to_string())?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&dest, std::fs::Permissions::from_mode(0o755))
            .map_err(|_| "OpenCode gagal disimpan.".to_string())?;
    }
    println!("OpenCode sudah terpasang.");
    Ok(dest)
}

fn asset() -> &'static Asset {
    if cfg!(windows) {
        &PINNED_OPENCODE.windows
    } else if cfg!(target_os = "macos") {
        &PINNED_OPENCODE.macos
    } else {
        &PINNED_OPENCODE.linux
    }
}

fn installed_path() -> Option<PathBuf> {
    let name = if cfg!(windows) {
        "opencode.exe"
    } else {
        "opencode"
    };
    Some(config_dir()?.join("sora").join("bin").join(name))
}

/// The pinned file is the executable itself; if the release ships an archive, T002 adds unpacking here.
fn download(url: &str) -> Result<Vec<u8>, String> {
    let fail = || "OpenCode gagal diunduh. Coba lagi nanti.".to_string();
    let mut reply = ureq::get(url)
        .header("User-Agent", sora_core::net::UA)
        .call()
        .map_err(|_| fail())?;
    reply
        .body_mut()
        .with_config()
        .limit(300 << 20)
        .read_to_vec()
        .map_err(|_| fail())
}

fn sha256_matches(bytes: &[u8], expected: &str) -> bool {
    !expected.is_empty() && sha256_hex(bytes).eq_ignore_ascii_case(expected)
}

/// Runs the engine: the TUI in this folder, or one question and out. The config (with the token) travels in the
/// child's environment only.
pub fn launch(saved: &Saved, model: Option<&str>, prompt: Option<&str>) -> Result<i32, String> {
    let http = UreqHttp::new();
    let models = api::models(&http, saved).map_err(api::text)?;
    let config = engine_config(saved, &models, model);
    let exe = ensure()?;
    let mut cmd = Command::new(exe);
    cmd.args(argv(prompt));
    config_env(&mut cmd, &config);
    let status = cmd
        .status()
        .map_err(|_| "OpenCode tidak bisa dijalankan.".to_string())?;
    Ok(status.code().unwrap_or(1))
}

/// Never --auto: the engine keeps asking before shell commands and edits outside the project.
fn argv(prompt: Option<&str>) -> Vec<String> {
    match prompt {
        None => vec![],
        Some(text) => vec![
            "run".to_string(),
            "--format".to_string(),
            "default".to_string(),
            text.to_string(),
        ],
    }
}

fn sha256_hex(bytes: &[u8]) -> String {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];
    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let mut msg = bytes.to_vec();
    let bit_len = (bytes.len() as u64) * 8;
    msg.push(0x80);
    while msg.len() % 64 != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());
    for chunk in msg.chunks(64) {
        let mut w = [0u32; 64];
        for (i, word) in w.iter_mut().take(16).enumerate() {
            *word = u32::from_be_bytes([
                chunk[4 * i],
                chunk[4 * i + 1],
                chunk[4 * i + 2],
                chunk[4 * i + 3],
            ]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ (!e & g);
            let t1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let t2 = s0.wrapping_add(maj);
            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(t1);
            d = c;
            c = b;
            b = a;
            a = t1.wrapping_add(t2);
        }
        for (slot, value) in h.iter_mut().zip([a, b, c, d, e, f, g, hh]) {
            *slot = slot.wrapping_add(value);
        }
    }
    h.iter().map(|v| format!("{v:08x}")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn the_hash_is_sha256() {
        assert_eq!(
            sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            sha256_hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert!(sha256_matches(
            b"abc",
            "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
        ));
        assert!(!sha256_matches(b"abc", "00"));
        assert!(!sha256_matches(b"abc", ""));
    }

    #[test]
    fn the_one_shot_arguments_carry_no_token_and_no_auto() {
        assert_eq!(argv(None), Vec::<String>::new());
        assert_eq!(argv(Some("hi")), vec!["run", "--format", "default", "hi"]);
        assert!(
            !argv(Some("hi"))
                .iter()
                .any(|a| a.contains("Bearer") || a == "--auto")
        );
    }

    /// The token must travel in the environment, never in the argument list a process list would show.
    #[test]
    fn the_config_goes_into_the_environment() {
        let mut cmd = Command::new("opencode");
        config_env(&mut cmd, &json!({ "model": "sora/main" }));
        let envs: Vec<_> = cmd.get_envs().collect();
        assert_eq!(envs.len(), 1);
        assert_eq!(envs[0].0.to_str().unwrap(), "OPENCODE_CONFIG_CONTENT");
        assert_eq!(
            envs[0].1.unwrap().to_str().unwrap(),
            "{\"model\":\"sora/main\"}"
        );
    }

    /// With T002 unfilled, nothing may be downloaded: the installer refuses instead of trusting a URL.
    #[test]
    fn the_installer_refuses_unpinned_releases() {
        assert!(PINNED_OPENCODE.version.is_empty());
        assert!(asset().url.is_empty() && asset().sha256.is_empty());
        let err = install().unwrap_err();
        assert_eq!(
            err,
            "OpenCode belum bisa dipasang otomatis. Pasang OpenCode dulu, lalu jalankan sora code lagi."
        );
    }
}
