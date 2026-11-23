//! Keeps the user's secrets in notes (passwords, PINs, card numbers, keys) away from outside services. Text bound
//! for the LLM gets a stable placeholder per secret (`⟦rahasia-N⟧`); the device puts the real value back where it
//! stays on the user's own devices (the chat on screen, writes to notes, local tools) and speaks a pointer to the
//! screen instead, since speech is made by a cloud model.
use serde_json::Value;

/// What a placeholder is spoken as.
pub const SPOKEN: &str = "(lihat di layar HP)";

/// The secrets seen in one conversation session, numbered in order of appearance.
#[derive(Default)]
pub struct Vault {
    secrets: Vec<String>,
}

/// Words a secret follows, longest first so `kode otp` wins over a bare match. ASCII, matched case-insensitively.
const KEYWORDS: [&str; 25] = [
    "kode verifikasi", "kode keamanan", "kode akses", "kata sandi", "kode otp", "recovery", "mnemonic", "rekening", "passcode",
    "password", "api key", "passwd", "apikey", "secret", "token", "sandi", "kunci", "seed", "npwp", "otp", "cvv",
    "cvc", "pin", "nik", "rek",
];

impl Vault {
    /// `text` with each secret replaced by its placeholder (a secret seen before keeps its number).
    pub fn redact(&mut self, text: &str) -> String {
        let mut spans = vec![];
        let mut start = 0;
        for line in text.split('\n') {
            spans.extend(line_secrets(line).into_iter().map(|(a, b)| (start + a, start + b)));
            start += line.len() + 1;
        }
        let mut out = text.to_string();
        for (a, b) in spans.into_iter().rev() {
            let token = self.token(&text[a..b]);
            out.replace_range(a..b, &token);
        }
        out
    }

    fn token(&mut self, secret: &str) -> String {
        let n = match self.secrets.iter().position(|s| s == secret) {
            Some(i) => i + 1,
            None => {
                self.secrets.push(secret.to_string());
                self.secrets.len()
            }
        };
        format!("⟦rahasia-{n}⟧")
    }

    /// Placeholders back to their secrets, for what stays on the user's devices.
    pub fn restore(&self, text: &str) -> String {
        self.swap(text, |s| s.to_string())
    }

    /// Placeholders as words to speak: the voice is made by a cloud model, so the secret is not read out.
    pub fn spoken(&self, text: &str) -> String {
        self.swap(text, |_| SPOKEN.to_string())
    }

    fn swap(&self, text: &str, with: impl Fn(&str) -> String) -> String {
        let mut out = text.to_string();
        for (i, s) in self.secrets.iter().enumerate() {
            out = out.replace(&format!("⟦rahasia-{}⟧", i + 1), &with(s));
        }
        out
    }

    /// A tool's reply: JSON redacted string by string (a secret runs to the end of its line inside the note, not
    /// into the JSON around it), anything else as text.
    pub fn redact_json_text(&mut self, text: &str) -> String {
        match serde_json::from_str::<Value>(text) {
            Ok(v) if v.is_object() || v.is_array() => self.redact_json(&v).to_string(),
            _ => self.redact(text),
        }
    }

    fn redact_json(&mut self, v: &Value) -> Value {
        match v {
            Value::String(s) => Value::String(self.redact(s)),
            Value::Array(a) => Value::Array(a.iter().map(|x| self.redact_json(x)).collect()),
            Value::Object(o) => Value::Object(o.iter().map(|(k, x)| (k.clone(), self.redact_json(x))).collect()),
            other => other.clone(),
        }
    }

    /// Every string inside `v` restored (a tool call's arguments).
    pub fn restore_json(&self, v: &Value) -> Value {
        match v {
            Value::String(s) => Value::String(self.restore(s)),
            Value::Array(a) => Value::Array(a.iter().map(|x| self.restore_json(x)).collect()),
            Value::Object(o) => Value::Object(o.iter().map(|(k, x)| (k.clone(), self.restore_json(x))).collect()),
            other => other.clone(),
        }
    }
}

/// Byte ranges of the secrets in one line, in order, not overlapping.
fn line_secrets(line: &str) -> Vec<(usize, usize)> {
    let mut found = vec![];
    if let Some(s) = after_keyword(line) {
        found.push(s);
    }
    found.extend(key_shaped(line));
    found.extend(card_numbers(line));
    let t = line.trim();
    if t.len() == 16 && t.bytes().all(|b| b.is_ascii_digit()) {
        let a = line.find(t).unwrap_or(0);
        found.push((a, a + 16)); // a NIK on its own line
    }
    found.sort();
    let mut out: Vec<(usize, usize)> = vec![];
    for s in found {
        if out.last().is_none_or(|l| s.0 >= l.1) {
            out.push(s);
        }
    }
    out
}

fn word_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b >= 0x80
}

/// The value after the first secret keyword: after a `:`/`=` (up to three plain words may sit between, as in
/// "password wifi kantor: …", and the value runs to the end of the line), or else the next word when it has a
/// digit or a symbol ("PIN 1234"); a plain word ("kunci rumah") is no secret.
fn after_keyword(line: &str) -> Option<(usize, usize)> {
    let low = line.to_ascii_lowercase();
    let b = low.as_bytes();
    let (_, end) = KEYWORDS.iter().find_map(|k| {
        low.match_indices(k).map(|(i, _)| (i, i + k.len())).find(|&(i, e)| (i == 0 || !word_byte(b[i - 1])) && (e == b.len() || !word_byte(b[e])))
    })?;
    let rest = &line[end..];
    if let Some(sep) = rest.find([':', '=']) {
        let between = &rest[..sep];
        if between.split_whitespace().count() <= 3 && !between.bytes().any(|c| c.is_ascii_digit()) {
            let v = rest[sep + 1..].trim();
            let a = end + sep + 1 + rest[sep + 1..].find(v).unwrap_or(0);
            return (v.chars().count() >= 3).then_some((a, a + v.len()));
        }
    }
    let lead = rest.len() - rest.trim_start().len();
    let word = rest.trim_start().split_whitespace().next()?;
    let secretish = word.chars().count() >= 3 && word.chars().any(|c| c.is_ascii_digit() || (c.is_ascii_punctuation() && c != '.'));
    secretish.then_some((end + lead, end + lead + word.len()))
}

/// Words shaped like well-known keys: OpenAI/GitHub/Slack/AWS keys and JWTs.
fn key_shaped(line: &str) -> Vec<(usize, usize)> {
    let mut out = vec![];
    let mut at = 0;
    for w in line.split(' ') {
        let t = w.trim_end_matches(['.', ',', ';', ')']);
        let alnum16 = |s: &str| s.len() == 16 && s.bytes().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit());
        let jwt = t.starts_with("eyJ") && t.split('.').count() == 3 && t.split('.').all(|p| p.len() >= 4);
        let key = (t.starts_with("sk-") && t.len() >= 20)
            || (t.starts_with("ghp_") && t.len() >= 30)
            || t.starts_with("github_pat_")
            || ((t.starts_with("xoxb-") || t.starts_with("xoxp-")) && t.len() >= 20)
            || (t.starts_with("AKIA") && alnum16(&t[4..]))
            || jwt;
        if key {
            out.push((at, at + t.len()));
        }
        at += w.len() + 1;
    }
    out
}

/// Runs of 13–19 digits (spaces or dashes between) that pass the Luhn check: payment cards.
fn card_numbers(line: &str) -> Vec<(usize, usize)> {
    let b = line.as_bytes();
    let mut out = vec![];
    let mut i = 0;
    while i < b.len() {
        if !b[i].is_ascii_digit() || (i > 0 && word_byte(b[i - 1])) {
            i += 1;
            continue;
        }
        let (mut j, mut last) = (i, i);
        while j < b.len() && (b[j].is_ascii_digit() || b[j] == b' ' || b[j] == b'-') {
            if b[j].is_ascii_digit() {
                last = j;
            }
            j += 1;
        }
        let digits: Vec<u32> = line[i..=last].bytes().filter(u8::is_ascii_digit).map(|c| (c - b'0') as u32).collect();
        if (13..=19).contains(&digits.len()) && luhn(&digits) {
            out.push((i, last + 1));
        }
        i = last + 1;
    }
    out
}

fn luhn(d: &[u32]) -> bool {
    let sum: u32 = d.iter().rev().enumerate().map(|(i, &x)| if i % 2 == 1 { let y = x * 2; if y > 9 { y - 9 } else { y } } else { x }).sum();
    sum % 10 == 0
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn hidden(text: &str) -> String {
        Vault::default().redact(text)
    }

    #[test]
    fn a_keyword_value_is_hidden_and_comes_back() {
        let mut v = Vault::default();
        let r = v.redact("wifi rumah\npassword: hunter2\nlantai 2");
        assert_eq!(r, "wifi rumah\npassword: ⟦rahasia-1⟧\nlantai 2");
        assert_eq!(v.restore(&r), "wifi rumah\npassword: hunter2\nlantai 2");
        assert_eq!(v.spoken("passwordnya ⟦rahasia-1⟧ ya"), "passwordnya (lihat di layar HP) ya");
    }

    #[test]
    fn the_same_secret_keeps_its_placeholder() {
        let mut v = Vault::default();
        assert_eq!(v.redact("sandi: abc123"), "sandi: ⟦rahasia-1⟧");
        assert_eq!(v.redact("PIN 4455"), "PIN ⟦rahasia-2⟧");
        assert_eq!(v.redact("Kata sandi = abc123"), "Kata sandi = ⟦rahasia-1⟧");
    }

    #[test]
    fn secrets_of_every_kind_are_hidden() {
        for (text, want) in [
            ("PIN 1234", "PIN ⟦rahasia-1⟧"),
            ("kode OTP 998877", "kode OTP ⟦rahasia-1⟧"),
            ("no. rek 1234567890", "no. rek ⟦rahasia-1⟧"),
            ("password wifi kantor: Rahasia!2024", "password wifi kantor: ⟦rahasia-1⟧"),
            ("kartu 4111 1111 1111 1111 exp 12/27", "kartu ⟦rahasia-1⟧ exp 12/27"),
            ("key sk-proj-AbCdEf1234567890XyZ", "key ⟦rahasia-1⟧"),
            ("ghp_abcdefghijklmnopqrstuvwxyz0123456789", "⟦rahasia-1⟧"),
            ("AKIAABCDEFGHIJKLMNOP aws", "⟦rahasia-1⟧ aws"),
            ("jwt eyJhbGciOi.eyJzdWIiOjF9.c2lnbmF0dXJl", "jwt ⟦rahasia-1⟧"),
            ("3201234567890001", "⟦rahasia-1⟧"),
        ] {
            assert_eq!(hidden(text), want, "{text}");
        }
    }

    #[test]
    fn ordinary_text_stays() {
        for text in [
            "pesanan 1234567812345678",
            "telepon 0812-3456-7890",
            "email budi@contoh.com",
            "kunci rumah di bawah pot",
            "pinjam buku ke Sari",
            "beli 2 kg beras",
            "",
        ] {
            assert_eq!(hidden(text), text, "{text}");
        }
    }

    #[test]
    fn a_tool_reply_is_redacted_value_by_value() {
        let mut v = Vault::default();
        let r = v.redact_json_text(r#"{"body":"sandi: x1y2z3\nlantai 2","title":"Wifi"}"#);
        assert_eq!(serde_json::from_str::<Value>(&r).unwrap(), json!({"body": "sandi: ⟦rahasia-1⟧\nlantai 2", "title": "Wifi"}));
        assert_eq!(v.restore("⟦rahasia-1⟧"), "x1y2z3");
        assert_eq!(v.redact_json_text("ERROR: pin 4455"), "ERROR: pin ⟦rahasia-2⟧", "plain text too");
    }

    #[test]
    fn json_strings_are_restored_anywhere() {
        let mut v = Vault::default();
        v.redact("pin: 9988");
        assert_eq!(v.restore_json(&json!({"body": "pin ⟦rahasia-1⟧", "n": 1, "xs": ["⟦rahasia-1⟧"]})), json!({"body": "pin 9988", "n": 1, "xs": ["9988"]}));
    }
}
