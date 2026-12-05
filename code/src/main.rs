//! sora code: the terminal front end of Sora Code. All text is plain Indonesian.
use serde_json::Value;
use sora_code::{
    ApiError, ModelInfo, Saved, api, launch, load_saved, login, models_lines, sign_in, usage_line,
};
use sora_core::pairing::SERVER;
use sora_core::ureq_http::UreqHttp;

const HELP: &str = "\
Sora Code di terminal.

Pemakaian:
  sora code                 buka Sora Code di folder ini
  sora code -p \"...\"        tanya sekali lalu keluar
  sora code usage           lihat sisa kuota
  sora code models          lihat daftar model
  sora code logout          keluar dari komputer ini
  sora code --model <id>    pakai model tertentu";

enum Action {
    Launch,
    Usage,
    Models,
    Logout,
}

fn main() {
    std::process::exit(run());
}

fn run() -> i32 {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.first().map(String::as_str) != Some("code") {
        println!("{HELP}");
        return 1;
    }
    match code(&args[1..]) {
        Ok(code) => code,
        Err(line) => {
            eprintln!("{line}");
            1
        }
    }
}

fn code(args: &[String]) -> Result<i32, String> {
    let mut action = Action::Launch;
    let mut model: Option<String> = None;
    let mut prompt: Option<String> = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-h" | "--help" => {
                println!("{HELP}");
                return Ok(0);
            }
            "usage" => action = Action::Usage,
            "models" => action = Action::Models,
            "logout" => action = Action::Logout,
            "-p" => {
                i += 1;
                prompt = Some(args.get(i).cloned().ok_or("Tulis pertanyaan setelah -p.")?);
            }
            "--model" => {
                i += 1;
                model = Some(
                    args.get(i)
                        .cloned()
                        .ok_or("Tulis nama model setelah --model.")?,
                );
            }
            other => return Err(format!("Perintah tidak dikenal: {other}")),
        }
        i += 1;
    }
    let http = UreqHttp::new();
    match action {
        Action::Logout => {
            if let Some(saved) = load_saved() {
                let _ = api::remove_computer(&http, &saved);
                login::forget();
            }
            println!("Sudah keluar.");
            Ok(0)
        }
        Action::Usage => {
            let (_, usage) = signed_usage(&http)?;
            println!("{}", usage_line(&usage));
            Ok(0)
        }
        Action::Models => {
            let list = signed_models(&http)?;
            if list.is_empty() {
                println!("Belum ada model yang tersedia.");
            }
            for line in models_lines(&list) {
                println!("{line}");
            }
            Ok(0)
        }
        Action::Launch => {
            let (saved, usage) = signed_usage(&http)?;
            if usage["available"].as_bool() != Some(true) {
                println!("{}", usage_line(&usage));
                return Ok(1);
            }
            Ok(launch(&saved, model.as_deref(), prompt.as_deref())?)
        }
    }
}

/// The saved sign-in (or a fresh one) and the usage the server reports for it; a spent session signs in again once.
fn signed_usage(http: &UreqHttp) -> Result<(Saved, Value), String> {
    let mut saved = match load_saved() {
        Some(s) => s,
        None => sign_in(SERVER, http)?,
    };
    match api::usage(http, &saved) {
        Ok(usage) => Ok((saved, usage)),
        Err(ApiError::Unauthorized) => {
            saved = sign_in(SERVER, http)?;
            let usage = api::usage(http, &saved).map_err(api::text)?;
            Ok((saved, usage))
        }
        Err(e) => Err(api::text(e)),
    }
}

fn signed_models(http: &UreqHttp) -> Result<Vec<ModelInfo>, String> {
    let mut saved = match load_saved() {
        Some(s) => s,
        None => sign_in(SERVER, http)?,
    };
    match api::models(http, &saved) {
        Ok(list) => Ok(list),
        Err(ApiError::Unauthorized) => {
            saved = sign_in(SERVER, http)?;
            api::models(http, &saved).map_err(api::text)
        }
        Err(e) => Err(api::text(e)),
    }
}
