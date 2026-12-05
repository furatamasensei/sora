//! The engine configuration the CLI hands the OpenCode child process (contracts/cli.md).
use crate::login::Saved;
use serde_json::{Value, json};

/// A model the server offers; markup > 1 means it uses the allowance that many times faster.
#[derive(Clone, Debug, PartialEq)]
pub struct ModelInfo {
    pub id: String,
    pub name: String,
    pub main: bool,
    pub markup: f64,
}

/// The OpenCode config: Sora's server is the only provider, so every call is metered.
pub fn engine_config(saved: &Saved, models: &[ModelInfo], model: Option<&str>) -> Value {
    let mut listed = serde_json::Map::new();
    for m in models {
        listed.insert(m.id.clone(), json!({ "name": m.name }));
    }
    let chosen = model
        .map(str::to_string)
        .or_else(|| models.iter().find(|m| m.main).map(|m| m.id.clone()))
        .or_else(|| models.first().map(|m| m.id.clone()))
        .unwrap_or_default();
    json!({
        "$schema": "https://opencode.ai/config.json",
        "provider": {
            "sora": {
                "npm": "@ai-sdk/openai-compatible",
                "name": "Sora Code",
                "options": {
                    "baseURL": format!("{}/code/v1", saved.server.trim_end_matches('/')),
                    "apiKey": saved.token,
                    "headers": { "x-sora-computer": saved.computer_id },
                },
                "models": Value::Object(listed),
            }
        },
        "model": format!("sora/{chosen}"),
        "enabled_providers": ["sora"],
        "share": "disabled",
        "autoupdate": false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn saved() -> Saved {
        Saved {
            token: "tok-secret".into(),
            computer_id: "0123456789abcdef".into(),
            server: "https://sora.test".into(),
        }
    }

    fn models() -> Vec<ModelInfo> {
        vec![
            ModelInfo {
                id: "main".into(),
                name: "Main".into(),
                main: true,
                markup: 1.0,
            },
            ModelInfo {
                id: "big".into(),
                name: "Big".into(),
                main: false,
                markup: 2.0,
            },
        ]
    }

    fn expected(model: &str) -> Value {
        json!({
            "$schema": "https://opencode.ai/config.json",
            "provider": {
                "sora": {
                    "npm": "@ai-sdk/openai-compatible",
                    "name": "Sora Code",
                    "options": {
                        "baseURL": "https://sora.test/code/v1",
                        "apiKey": "tok-secret",
                        "headers": { "x-sora-computer": "0123456789abcdef" }
                    },
                    "models": { "main": { "name": "Main" }, "big": { "name": "Big" } }
                }
            },
            "model": format!("sora/{model}"),
            "enabled_providers": ["sora"],
            "share": "disabled",
            "autoupdate": false
        })
    }

    /// The engine must never reach a provider the user configured: only "sora" is enabled and listed.
    #[test]
    fn the_default_config_is_exactly_the_contract() {
        assert_eq!(engine_config(&saved(), &models(), None), expected("main"));
    }

    #[test]
    fn the_model_flag_overrides_the_main_model() {
        assert_eq!(
            engine_config(&saved(), &models(), Some("big"))["model"],
            "sora/big"
        );
    }

    /// A process list shows the arguments; the environment is the only place the token may appear.
    #[test]
    fn the_token_appears_only_as_the_api_key() {
        let text = engine_config(&saved(), &models(), None).to_string();
        assert_eq!(text.matches("tok-secret").count(), 1);
    }
}
