//! The account calls the CLI makes: the model list, the usage line and removing this computer.
use crate::config::ModelInfo;
use crate::login::Saved;
use serde_json::Value;
use sora_core::Http;

/// A refused call: the session is gone (sign in again) or any other failure with a plain Indonesian line.
pub enum ApiError {
    Unauthorized,
    Failed(String),
}

/// What the user sees for a failed call.
pub fn text(err: ApiError) -> String {
    match err {
        ApiError::Unauthorized => "Sesi kamu sudah habis. Jalankan sora code lagi.".to_string(),
        ApiError::Failed(line) => line,
    }
}

/// The models the caller's plan offers on the active backend.
pub fn models(http: &dyn Http, saved: &Saved) -> Result<Vec<ModelInfo>, ApiError> {
    let reply = get(http, saved, "models")?;
    Ok(reply["data"]
        .as_array()
        .map(|list| list.as_slice())
        .unwrap_or_default()
        .iter()
        .map(|m| ModelInfo {
            id: m["id"].as_str().unwrap_or_default().to_string(),
            name: m["name"].as_str().unwrap_or_default().to_string(),
            main: m["main"].as_bool().unwrap_or(false),
            markup: m["markup"].as_f64().unwrap_or(1.0),
        })
        .collect())
}

/// {available, percent, reset, main}.
pub fn usage(http: &dyn Http, saved: &Saved) -> Result<Value, ApiError> {
    get(http, saved, "usage")
}

/// Revokes this computer on the server (DELETE /code/v1/computers/{id}).
pub fn remove_computer(http: &dyn Http, saved: &Saved) -> Result<(), ApiError> {
    let url = format!("{}/code/v1/computers/{}", base(saved), saved.computer_id);
    let auth = format!("Bearer {}", saved.token);
    let request = http.send(
        "DELETE",
        &url,
        &[
            ("Authorization", auth.as_str()),
            ("User-Agent", sora_core::net::UA),
            ("Accept", "application/json"),
        ],
        b"",
    );
    let (status, body) = request.map_err(|_| ApiError::Failed(unreachable()))?;
    if status == 401 {
        return Err(ApiError::Unauthorized);
    }
    if (200..300).contains(&status) || status == 404 {
        return Ok(());
    }
    Err(ApiError::Failed(message_of(&body)))
}

fn get(http: &dyn Http, saved: &Saved, what: &str) -> Result<Value, ApiError> {
    let url = format!("{}/code/v1/{what}", base(saved));
    let auth = format!("Bearer {}", saved.token);
    let request = http.send(
        "GET",
        &url,
        &[
            ("Authorization", auth.as_str()),
            ("User-Agent", sora_core::net::UA),
            ("Accept", "application/json"),
        ],
        b"",
    );
    let (status, body) = request.map_err(|_| ApiError::Failed(unreachable()))?;
    if status == 401 {
        return Err(ApiError::Unauthorized);
    }
    if !(200..300).contains(&status) {
        return Err(ApiError::Failed(message_of(&body)));
    }
    serde_json::from_slice(&body)
        .map_err(|_| ApiError::Failed("Jawaban server tidak dikenali.".to_string()))
}

/// The server writes its refusals in plain Indonesian (contracts/code-api.md), so show that line as is.
fn message_of(body: &[u8]) -> String {
    serde_json::from_slice::<Value>(body)
        .ok()
        .and_then(|v| v["error"]["message"].as_str().map(str::to_string))
        .unwrap_or_else(|| "Sora Code lagi nggak bisa dibuka, coba lagi nanti.".to_string())
}

fn base(saved: &Saved) -> &str {
    saved.server.trim_end_matches('/')
}

fn unreachable() -> String {
    "Server Sora lagi nggak bisa dihubungi. Coba lagi nanti.".to_string()
}

/// "Sora Code: 37% terpakai. Terisi lagi tanggal 2026-12-31." (contracts/cli.md).
pub fn usage_line(usage: &Value) -> String {
    if usage["available"].as_bool() != Some(true) {
        return "Sora Code belum tersedia di paketmu.".to_string();
    }
    let percent = usage["percent"].as_u64().unwrap_or(0);
    match usage["reset"].as_str() {
        Some(reset) => format!("Sora Code: {percent}% terpakai. Terisi lagi tanggal {reset}."),
        None => format!("Sora Code: {percent}% terpakai."),
    }
}

/// One line per model, the main one marked and a marked-up one saying so.
pub fn models_lines(models: &[ModelInfo]) -> Vec<String> {
    models
        .iter()
        .map(|m| {
            let mut line = format!("{} — {}", m.id, m.name);
            if m.main {
                line.push_str(" (utama)");
            }
            if m.markup > 1.0 {
                line.push_str(&format!(" (memakai kuota {}x lebih cepat)", m.markup));
            }
            line
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fake {
        status: u16,
        body: &'static str,
    }

    impl Http for Fake {
        fn send(
            &self,
            _: &str,
            _: &str,
            _: &[(&str, &str)],
            _: &[u8],
        ) -> Result<(u16, Vec<u8>), String> {
            Ok((self.status, self.body.as_bytes().to_vec()))
        }

        fn stream_lines(
            &self,
            _: &str,
            _: &[(&str, &str)],
            _: &[u8],
            _: &mut dyn FnMut(&str) -> bool,
        ) -> Result<u16, String> {
            unimplemented!()
        }
    }

    fn saved() -> Saved {
        Saved {
            token: "t".into(),
            computer_id: "0123456789abcdef".into(),
            server: "https://x".into(),
        }
    }

    #[test]
    fn usage_reads_like_the_contract() {
        let available =
            serde_json::json!({ "available": true, "percent": 37, "reset": "2026-12-31" });
        assert_eq!(
            usage_line(&available),
            "Sora Code: 37% terpakai. Terisi lagi tanggal 2026-12-31."
        );
        let closed = serde_json::json!({ "available": false, "percent": 0 });
        assert_eq!(usage_line(&closed), "Sora Code belum tersedia di paketmu.");
        let no_reset = serde_json::json!({ "available": true, "percent": 5 });
        assert_eq!(usage_line(&no_reset), "Sora Code: 5% terpakai.");
    }

    #[test]
    fn models_mark_the_main_and_the_marked_up_ones() {
        let list = vec![
            ModelInfo {
                id: "a".into(),
                name: "A".into(),
                main: true,
                markup: 1.0,
            },
            ModelInfo {
                id: "b".into(),
                name: "B".into(),
                main: false,
                markup: 2.0,
            },
        ];
        assert_eq!(
            models_lines(&list),
            vec![
                "a — A (utama)".to_string(),
                "b — B (memakai kuota 2x lebih cepat)".to_string()
            ]
        );
    }

    #[test]
    fn the_model_list_and_a_spent_session_are_read() {
        let http = Fake {
            status: 200,
            body: r#"{"object":"list","data":[{"id":"a","object":"model","name":"A","main":true,"markup":1.0}]}"#,
        };
        let list = models(&http, &saved()).ok().expect("a list");
        assert_eq!(list.len(), 1);
        assert!(list[0].main);
        let spent = Fake {
            status: 401,
            body: "",
        };
        assert!(matches!(
            models(&spent, &saved()),
            Err(ApiError::Unauthorized)
        ));
    }

    #[test]
    fn a_refusal_keeps_the_servers_own_indonesian_line() {
        let http = Fake {
            status: 402,
            body: r#"{"error":{"message":"Kuota Sora Code bulan ini sudah habis. Terisi lagi tanggal 2026-12-31.","type":"sora_code","code":"code_quota_exceeded"},"reset":"2026-12-31"}"#,
        };
        match usage(&http, &saved()) {
            Err(ApiError::Failed(line)) => {
                assert_eq!(
                    line,
                    "Kuota Sora Code bulan ini sudah habis. Terisi lagi tanggal 2026-12-31."
                )
            }
            _ => panic!("expected the refusal"),
        }
    }

    #[test]
    fn an_empty_session_is_not_a_server_line() {
        assert_eq!(
            text(ApiError::Unauthorized),
            "Sesi kamu sudah habis. Jalankan sora code lagi."
        );
    }
}
