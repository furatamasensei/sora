//! JSON / multipart helpers on top of the platform's [`Http`].
use crate::Http;
use serde_json::Value;

/// OpenCode Go rejects generic HTTP-library user agents (Cloudflare 1010).
pub const UA: &str = "sora/0.1";

pub fn post_json(http: &dyn Http, url: &str, key: &str, extra: &[(&str, &str)], body: &Value) -> Result<Value, String> {
    let auth = format!("Bearer {key}");
    let mut h = vec![("Authorization", auth.as_str()), ("User-Agent", UA), ("Content-Type", "application/json")];
    h.extend_from_slice(extra);
    json_reply(url, http.send("POST", url, &h, body.to_string().as_bytes()))
}

pub fn get_json(http: &dyn Http, url: &str, query: &[(&str, &str)]) -> Result<Value, String> {
    let q: Vec<String> = query.iter().map(|(k, v)| format!("{}={}", encode(k), encode(v))).collect();
    let full = if q.is_empty() { url.to_string() } else { format!("{url}?{}", q.join("&")) };
    json_reply(url, http.send("GET", &full, &[("User-Agent", UA)], &[]))
}

pub fn json_reply(url: &str, r: Result<(u16, Vec<u8>), String>) -> Result<Value, String> {
    let (status, body) = r.map_err(|e| format!("{url}: {e}"))?;
    let text = String::from_utf8_lossy(&body);
    if !(200..300).contains(&status) {
        return Err(format!("{url} → HTTP {status}: {}", text.chars().take(500).collect::<String>()));
    }
    serde_json::from_str(&text).map_err(|e| format!("{url}: JSON rusak: {e}"))
}

/// `multipart/form-data` body; returns (content type, body).
pub fn multipart(fields: &[(&str, &str)], file: (&str, &str, &str, &[u8])) -> (String, Vec<u8>) {
    let boundary = "soraBoundary7MA4YWxkTrZu0gW";
    let mut b = vec![];
    for (k, v) in fields {
        b.extend(format!("--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n").bytes());
    }
    let (name, filename, mime, data) = file;
    b.extend(format!("--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"; filename=\"{filename}\"\r\nContent-Type: {mime}\r\n\r\n").bytes());
    b.extend_from_slice(data);
    b.extend(format!("\r\n--{boundary}--\r\n").bytes());
    (format!("multipart/form-data; boundary={boundary}"), b)
}

/// Percent-encoding for query values.
pub fn encode(s: &str) -> String {
    s.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => (b as char).to_string(),
            b' ' => "+".into(),
            _ => format!("%{b:02X}"),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    #[test]
    fn encodes_query() {
        assert_eq!(super::encode("cafe in Nganjuk&x=é"), "cafe+in+Nganjuk%26x%3D%C3%A9");
    }

    #[test]
    fn multipart_layout() {
        let (ct, b) = super::multipart(&[("model", "w")], ("file", "a.wav", "audio/wav", b"XY"));
        let s = String::from_utf8(b).unwrap();
        assert!(ct.starts_with("multipart/form-data; boundary="));
        assert!(s.contains("name=\"model\"\r\n\r\nw\r\n") && s.contains("filename=\"a.wav\"") && s.ends_with("XY\r\n--soraBoundary7MA4YWxkTrZu0gW--\r\n"));
    }
}
