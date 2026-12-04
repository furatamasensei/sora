//! The Sorarin server this build talks to, shared by the phone and the computer.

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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn built_in_settings_name_the_build_server() {
        let env = on_server(include_str!("../../app/native/hub/phone.env"));
        assert!(env.contains(SERVER));
        if SERVER != DEPLOYED {
            assert!(!env.contains(DEPLOYED));
        }
    }
}
