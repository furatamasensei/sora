//! Pairing glasses to an account: the QR the phone shows, the env the glasses build from it.

/// The deployed server, as written in the phone's built-in settings (app/native/hub/phone.env).
pub const DEPLOYED: &str = "https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io";

/// The server this build talks to: `SORARIN_SERVER` at build time (a local one for development), else [`DEPLOYED`].
pub const SERVER: &str = match option_env!("SORARIN_SERVER") {
    Some(s) => s,
    None => DEPLOYED,
};

/// Built-in provider settings pointed at [`SERVER`] (they name the deployed one).
pub fn on_server(env: &str) -> String {
    env.replace(DEPLOYED, SERVER)
}

/// What the phone's QR carries: the WiFi to join and the one-time code to claim a session.
pub struct Qr {
    pub ssid: String,
    pub password: String,
    pub code: String,
}

/// JSON `{"s","p","c"}`. An empty password is an open network; ssid and code must be non-empty.
pub fn parse_qr(text: &str) -> Option<Qr> {
    let v: serde_json::Value = serde_json::from_str(text).ok()?;
    let get = |k: &str| v.get(k)?.as_str().map(str::to_string);
    let q = Qr { ssid: get("s")?, password: get("p")?, code: get("c")? };
    (!q.ssid.is_empty() && !q.code.is_empty()).then_some(q)
}

/// `built` (the non-secret provider settings, ending in a newline) plus WiFi and the session token
/// as every provider's key: the server accepts the token in place of the real keys.
pub fn glasses_env(built: &str, ssid: &str, password: &str, token: &str) -> String {
    let keys: String = ["OPENROUTER", "GROQ", "OPENCODE", "TAVILY"].iter().map(|p| format!("{p}_API_KEY={token}\n")).collect();
    format!("{built}WIFI_SSID={ssid}\nWIFI_PASSWORD={password}\n{keys}")
}

/// The server answers 410 once the glasses were unpaired from the account.
pub fn unpaired(status: u16) -> bool {
    status == 410
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::parse_config;
    use serde_json::json;

    #[test]
    fn qr_roundtrip_odd_password() {
        let q = parse_qr(&json!({"s":"Rumah 5G","p":"a\"b\\c é","c":"K7Q2"}).to_string()).unwrap();
        assert_eq!((q.ssid.as_str(), q.password.as_str(), q.code.as_str()), ("Rumah 5G", "a\"b\\c é", "K7Q2"));
        assert!(parse_qr(r#"{"s":"Kafe","p":"","c":"X"}"#).is_some()); // open network
    }

    #[test]
    fn qr_rejects_garbage() {
        assert!(parse_qr("hello").is_none());
        assert!(parse_qr(r#"{"s":"","p":"x","c":"y"}"#).is_none());
        assert!(parse_qr(r#"{"s":"a","p":"x"}"#).is_none());
    }

    #[test]
    fn glasses_env_has_keys() {
        let env = glasses_env(include_str!("../../app/native/hub/phone.env"), "w", "p", "tok");
        assert!(parse_config(&env).is_ok());
        assert!(env.contains("GROQ_API_KEY=tok") && env.contains("WIFI_SSID=w"));
    }

    #[test]
    fn only_410_unpairs() {
        assert!(unpaired(410));
        assert!(!unpaired(401) && !unpaired(500) && !unpaired(0));
    }
}
