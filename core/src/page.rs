//! A web page's readable text, for `baca_halaman`: the link of what the user is looking at (the phone's assistant
//! gets it from the app on screen), read whole instead of only the visible part.
use crate::Http;

/// Longest text handed to the model.
pub const MAX: usize = 12_000;

/// GETs `url` (http/https only) and returns (title, text).
pub fn read(http: &dyn Http, url: &str) -> Result<(String, String), String> {
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return Err("hanya link http/https yang bisa dibaca".into());
    }
    let (status, body) = http.send("GET", url, &[("User-Agent", crate::net::UA), ("Accept", "text/html")], &[])?;
    if !(200..300).contains(&status) {
        return Err(format!("halaman tidak bisa dibuka (HTTP {status})"));
    }
    Ok(text_of(&String::from_utf8_lossy(&body)))
}

/// (title, readable text) of an HTML document: scripts, styles and navigation dropped, tags removed, entities for the
/// common characters decoded, whitespace collapsed, capped at [`MAX`].
pub fn text_of(html: &str) -> (String, String) {
    let lower = html.to_lowercase();
    let title = lower
        .find("<title")
        .and_then(|s| lower[s..].find('>').map(|e| s + e + 1))
        .and_then(|s| lower[s..].find("</title>").map(|e| (s, s + e)))
        .map(|(s, e)| collapse(&decode(&html[s..e])))
        .unwrap_or_default();
    let mut out = String::new();
    let mut i = 0;
    while i < html.len() {
        if html[i..].starts_with('<') {
            let rest = &lower[i..];
            // whole blocks that are never reading matter
            if let Some(tag) = ["script", "style", "nav", "header", "footer", "noscript", "svg", "head"]
                .iter()
                .find(|t| rest[1..].starts_with(*t) && rest[1 + t.len()..].starts_with(|c: char| c == '>' || c.is_whitespace()))
            {
                let close = format!("</{tag}");
                i += rest.find(&close).map_or(html.len() - i, |e| e + close.len());
                i += lower[i..].find('>').map_or(0, |e| e + 1);
                continue;
            }
            let end = rest.find('>').map_or(html.len() - i, |e| e + 1);
            // block ends become spaces so words from neighbouring blocks don't run together
            out.push(' ');
            i += end;
        } else {
            let next = html[i..].find('<').map_or(html.len(), |n| i + n);
            out.push_str(&html[i..next]);
            i = next;
        }
    }
    let mut text = collapse(&decode(&out));
    if text.chars().count() > MAX {
        text = text.chars().take(MAX).collect::<String>() + "…";
    }
    (title, text)
}

fn decode(s: &str) -> String {
    s.replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'")
}

fn collapse(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reading_text_without_scripts_styles_or_navigation() {
        let html = "<html><head><title>Bebek  Mandarin</title><style>p{color:red}</style></head><body>\
                    <nav><a href=/>Beranda</a></nav><h1>Bebek</h1><p>Itik &amp; bebek<br>itu   sekerabat.</p>\
                    <script>var x = '<p>bukan</p>';</script><footer>hak cipta</footer></body></html>";
        let (title, text) = text_of(html);
        assert_eq!(title, "Bebek Mandarin");
        assert_eq!(text, "Bebek Itik & bebek itu sekerabat.");
    }

    #[test]
    fn long_pages_are_capped() {
        let (_, text) = text_of(&format!("<p>{}</p>", "kata ".repeat(5000)));
        assert_eq!(text.chars().count(), MAX + 1, "capped, with an ellipsis");
    }

    struct Never;
    impl Http for Never {
        fn send(&self, _: &str, _: &str, _: &[(&str, &str)], _: &[u8]) -> Result<(u16, Vec<u8>), String> {
            panic!("must not fetch")
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn only_web_links() {
        assert!(read(&Never, "file:///etc/passwd").is_err());
        assert!(read(&Never, "javascript:alert(1)").is_err());
    }
}
