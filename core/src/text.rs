//! Text rules around speech: wake word, "stop" phrases, cleaning replies for the voice.

/// If `text` starts (within its first few words) with the wake phrase, returns what follows it.
/// Tolerates one typo per word of 4+ letters and ~1 per 3 letters when glued, since Whisper spells
/// casual words inconsistently ("halo bro" comes out as "Alobru").
pub fn wake_match(text: &str, wake: &str) -> Option<String> {
    let norm = |s: &str| -> Vec<String> {
        s.to_lowercase()
            .chars()
            .map(|c| if c.is_alphanumeric() { c } else { ' ' })
            .collect::<String>()
            .split_whitespace()
            // one greeting in any language: "hai sora" answers an English "hey sora" / "hi sora"
            .map(|w| if matches!(w, "hai" | "hay" | "hei" | "hey" | "hi") { "hai".into() } else { String::from(w) })
            .collect()
    };
    let (t, w) = (norm(text), norm(wake));
    if w.is_empty() {
        return None;
    }
    // Words of 3 letters or less must match exactly: one typo turns a wake word "ayu" into "ayo", said all the time.
    // Whisper often adds an "h" ("hey sora" → "eh surah", "Sarah"); ignore it unless the wake word has one.
    let trim = |a: &str, b: &str| -> String { if b.ends_with('h') { a } else { a.strip_suffix('h').unwrap_or(a) }.to_string() };
    let close = |a: &str, b: &str| edit_distance(&trim(a, b), b) <= usize::from(b.chars().count() > 3);
    let glued = w.concat();
    let n = glued.chars().count();
    let close_glued = |a: &str| edit_distance(&trim(a, &glued), &glued) <= if n > 3 { n / 3 } else { 0 };
    (0..t.len().min(4)).find_map(|i| {
        // Either word by word, or glued together ("halokawan").
        if i + w.len() <= t.len() && t[i..i + w.len()].iter().zip(&w).all(|(a, b)| close(a, b)) {
            return Some(t[i + w.len()..].join(" "));
        }
        close_glued(&t[i]).then(|| t[i + 1..].join(" "))
    })
}

/// Did `heard` (a transcript) say the `expected` sentence? At least 60% of its words must appear,
/// each allowing the same typos as the wake word, so Whisper's spelling slips still pass but noise doesn't.
pub fn said(heard: &str, expected: &str) -> bool {
    let words = |s: &str| -> Vec<String> {
        s.to_lowercase().chars().map(|c| if c.is_alphanumeric() { c } else { ' ' }).collect::<String>().split_whitespace().map(String::from).collect()
    };
    let (h, e) = (words(heard), words(expected));
    let close = |a: &str, b: &str| edit_distance(a, b) <= usize::from(b.chars().count() > 3);
    let hits = e.iter().filter(|w| h.iter().any(|x| close(x, w))).count();
    !e.is_empty() && hits * 10 >= e.len() * 6
}

pub fn edit_distance(a: &str, b: &str) -> usize {
    let b: Vec<char> = b.chars().collect();
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for (i, ca) in a.chars().enumerate() {
        let mut prev = row[0];
        row[0] = i + 1;
        for (j, &cb) in b.iter().enumerate() {
            let cur = row[j + 1];
            row[j + 1] = (prev + usize::from(ca != cb)).min(row[j] + 1).min(cur + 1);
            prev = cur;
        }
    }
    row[b.len()]
}

/// "stop", "udah", "gak jadi"…: a short utterance whose only point is to stop the assistant.
pub fn is_stop(t: &str) -> bool {
    let t = t.to_lowercase();
    let words: Vec<&str> = t.split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).collect();
    const STOP: [&str; 8] = ["stop", "berhenti", "udah", "sudah", "cukup", "batal", "diam", "stopp"];
    words.len() <= 4
        && (words.iter().any(|w| STOP.contains(w))
            || words.windows(2).any(|p| p[1] == "jadi" && ["gak", "ga", "nggak", "enggak", "tidak", "ngga", "gk"].contains(&p[0])))
}

/// "umm…", "hmm": a hesitation, not a command. Every word must be one, so "ya" or "apa itu" is not filler.
pub fn is_filler(text: &str) -> bool {
    let t = text.to_lowercase();
    let words: Vec<&str> = t.split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).collect();
    const FILLER: [&str; 19] =
        ["um", "umm", "uhm", "uh", "uhh", "er", "erm", "hmm", "hm", "ehm", "eh", "ehh", "anu", "em", "emm", "mm", "mmm", "eee", "hmmm"];
    !words.is_empty() && words.iter().all(|w| FILLER.contains(w))
}

/// Replies are written for the screen (markdown, links); read aloud only the words.
pub fn plain_for_speech(t: &str) -> String {
    spoken_rupiah(&without_ui(t))
        .lines()
        .map(|l| l.trim_start_matches(|c: char| c == '#' || c == '-' || c == '>' || c.is_whitespace()))
        .filter(|l| !l.is_empty() && !l.starts_with("http"))
        .map(|l| l.replace(['*', '`', '_'], ""))
        .collect::<Vec<_>>()
        .join(". ")
        .replace("..", ".")
}

/// A rupiah amount from a tool argument: a number, or words as said ("500 juta", "1,5 miliar", "500rb",
/// "Rp2.500.000"). Models miscount zeros on big amounts (500 triliun came as 500000000000000000), so the
/// tools take the words and count here.
pub fn rupiah(v: &serde_json::Value) -> Option<u64> {
    if let Some(n) = v.as_f64() {
        return (n >= 0.0).then(|| n.round() as u64);
    }
    let s = v.as_str()?.to_lowercase().replace("rp", "");
    let s = s.trim();
    let end = s.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == ',')).unwrap_or(s.len());
    let (num, unit) = (&s[..end], s[end..].trim().trim_end_matches('.'));
    let scale: f64 = match unit {
        "" => 1.0,
        "rb" | "ribu" | "k" => 1e3,
        "jt" | "juta" => 1e6,
        "m" | "miliar" | "milyar" => 1e9,
        "t" | "triliun" => 1e12,
        _ => return None,
    };
    // "1,5" / "1.5" before a scale word is a fraction; anything else with separators is digit grouping
    let parts: Vec<&str> = num.split(['.', ',']).collect();
    let value: f64 = if scale > 1.0 && parts.len() == 2 && parts[1].len() <= 2 {
        format!("{}.{}", parts[0], parts[1]).parse().ok()?
    } else {
        parts.concat().parse().ok()?
    };
    Some((value * scale).round() as u64)
}

/// Big rupiah amounts in words, the way a person says them: "Rp500.000.000.000.000" → "500 triliun rupiah",
/// "Rp2,500,000" → "2.5 million rupiah" (dots group Indonesian text, commas English). Read digit by digit group,
/// the voice said "lima ratus juta juta triliun".
fn spoken_rupiah(t: &str) -> String {
    let mut out = String::new();
    let mut rest = t;
    while let Some(i) = rest.find("Rp") {
        out.push_str(&rest[..i]);
        let after = rest[i + 2..].trim_start();
        let len = after.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == ',')).unwrap_or(after.len());
        let num = after[..len].trim_end_matches(['.', ',']);
        let sep = if num.contains('.') { '.' } else { ',' };
        let groups: Vec<&str> = num.split(sep).collect();
        let grouped = (3..=6).contains(&groups.len()) && groups[1..].iter().all(|g| g.len() == 3) && (1..=3).contains(&groups[0].len());
        if !grouped || groups[0].chars().any(|c| !c.is_ascii_digit()) {
            out.push_str("Rp");
            rest = &rest[i + 2..];
            continue;
        }
        let words: [&str; 4] = if sep == '.' { ["juta", "miliar", "triliun", "ribu triliun"] } else { ["million", "billion", "trillion", "quadrillion"] };
        let k = groups.len() - 3; // 3 groups = juta
        let int: String = groups[..groups.len() - 2 - k].concat();
        let frac: String = groups[groups.len() - 2 - k..].concat().trim_end_matches('0').chars().take(2).collect();
        let n = if frac.is_empty() { int } else { format!("{int}{}{frac}", if sep == '.' { ',' } else { '.' }) };
        out.push_str(&format!("{n} {} rupiah", words[k]));
        rest = &after[num.len()..];
    }
    out.push_str(rest);
    out
}

/// The text without its ```openui UI blocks (shown in the chat, never spoken); an unclosed one runs to the end.
pub fn without_ui(t: &str) -> String {
    let mut out = String::new();
    let mut rest = t;
    while let Some(i) = rest.find("```openui") {
        out.push_str(&rest[..i]);
        let after = &rest[i + "```openui".len()..];
        rest = after.find("```").map_or("", |j| &after[j + 3..]);
    }
    out.push_str(rest);
    out
}

pub fn capitalize(s: &str) -> String {
    let mut c = s.chars();
    c.next().map(|f| f.to_uppercase().chain(c).collect()).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn phrase_said() {
        assert!(said("Bro, cari kafe terdekat.", "bro, cari kafe terdekat"));
        assert!(said("bro cari kafe terdekat", "bro, cari kafe terdekat"));
        assert!(said("Brok, cari kafe terdekad", "bro, cari kafe terdekat")); // spelling slips
        assert!(said("Bro.", "bro"));
        assert!(!said("", "bro"));
        assert!(!said("Terima kasih.", "bro, cari kafe terdekat")); // Whisper's usual noise hallucination
        assert!(!said("ibu", "bro"));
        assert!(!said("bro", "bro, gimana cuaca hari ini?"));
    }

    #[test]
    fn wake_word_matching() {
        let w = "halo kawan";
        assert_eq!(wake_match("Halo, Kawan.", w).as_deref(), Some(""));
        assert_eq!(wake_match("Hallo kawan, ini apa?", w).as_deref(), Some("ini apa"));
        assert_eq!(wake_match("eh halo kawin cari kafe", w).as_deref(), Some("cari kafe"));
        assert_eq!(wake_match("Halokawan terjemahkan ini", w).as_deref(), Some("terjemahkan ini"));
        assert_eq!(wake_match("terima kasih", w), None);
        assert_eq!(wake_match("aku bilang ke dia nanti halo kawan", w), None); // not near the start
        let b = "halo bro";
        assert_eq!(wake_match("Alobru", b).as_deref(), Some(""));
        assert_eq!(wake_match("Halo bro, ini apa?", b).as_deref(), Some("ini apa"));
        assert_eq!(wake_match("Anu Bru.", b), None);
        let j = "jarvis";
        assert_eq!(wake_match("Jervis.", j).as_deref(), Some(""));
        assert_eq!(wake_match("jadi gitu", j), None);
        let y = "ayu";
        assert_eq!(wake_match("Ayu, ini apa?", y).as_deref(), Some("ini apa"));
        assert_eq!(wake_match("Ayu.", y).as_deref(), Some(""));
        assert_eq!(wake_match("ayo makan", y), None); // one letter off, but a different word
        assert_eq!(wake_match("ay ini apa", y), None);
        // Whisper's spellings of "hey sora" from the mic log: a trailing "h" is added.
        let s = "sora";
        assert_eq!(wake_match("eh surah", s).as_deref(), Some(""));
        assert_eq!(wake_match("Oke, Sarah. Apa agenda gua?", s).as_deref(), Some("apa agenda gua"));
        assert_eq!(wake_match("suara ini apa", s), None);
        // the default wake word, said in English (the app in English): the greeting counts, not its spelling
        let h = "hai sora";
        for t in ["Hey Sora, what's on my agenda?", "Hi Sora, what's on my agenda?", "Hai Sora, what's on my agenda?"] {
            assert_eq!(wake_match(t, h).as_deref(), Some("what s on my agenda"), "{t}");
        }
        assert_eq!(wake_match("hello sora", h), None);
    }

    #[test]
    fn rupiah_amounts() {
        use serde_json::json;
        assert_eq!(rupiah(&json!(500000)), Some(500_000));
        assert_eq!(rupiah(&json!("500 juta")), Some(500_000_000));
        assert_eq!(rupiah(&json!("500 triliun")), Some(500_000_000_000_000));
        assert_eq!(rupiah(&json!("1,5 miliar")), Some(1_500_000_000));
        assert_eq!(rupiah(&json!("500rb")), Some(500_000));
        assert_eq!(rupiah(&json!("Rp2.500.000")), Some(2_500_000));
        assert_eq!(rupiah(&json!("lima")), None);
        assert_eq!(plain_for_speech("Utangmu Rp500.000.000.000.000 (500 triliun)."), "Utangmu 500 triliun rupiah (500 triliun).");
        assert_eq!(plain_for_speech("Teguh pinjam Rp500.000.000 dari kamu."), "Teguh pinjam 500 juta rupiah dari kamu.");
        assert_eq!(plain_for_speech("Total Rp2.500.000, sisa Rp50.000."), "Total 2,5 juta rupiah, sisa Rp50.000.");
        assert_eq!(plain_for_speech("You owe Rp2,500,000."), "You owe 2.5 million rupiah.");
    }

    #[test]
    fn stop_phrases() {
        for t in ["Stop.", "udah udah", "Gak jadi deh", "nggak jadi", "cukup, Sora", "berhenti"] {
            assert!(is_stop(t), "{t}");
        }
        for t in ["cari kafe yang sudah buka", "jadi gimana cuacanya", "ini apa?", "stop kontak di dekat sini ada di mana ya"] {
            assert!(!is_stop(t), "{t}");
        }
    }

    #[test]
    fn filler_words() {
        for t in ["umm", "Hmm...", "umm, uhm"] {
            assert!(is_filler(t), "{t}");
        }
        for t in ["stop", "ya", "apa itu", ""] {
            assert!(!is_filler(t), "{t}");
        }
    }

    #[test]
    fn speech_text_drops_markdown() {
        let t = "## Hasil\nItu **Djarum Black**.\n- rasa *matcha*\nhttps://x.y\n";
        assert_eq!(plain_for_speech(t), "Hasil. Itu Djarum Black. rasa matcha");
    }

    #[test]
    fn the_ui_block_under_a_reply_is_never_spoken() {
        let t = "Bulan ini kamu habis Rp1,2 juta.\n\n```openui\nroot = Card(\"Pengeluaran\", [s])\ns = Stat(\"Total\", \"Rp1,2 jt\")\n```\nMau dirinci?";
        assert_eq!(plain_for_speech(t), "Bulan ini kamu habis Rp1,2 juta.. Mau dirinci?".replace("..", "."));
        let open = "Ini ringkasannya.\n```openui\nroot = Card(\"x\"";
        assert_eq!(plain_for_speech(open), "Ini ringkasannya.", "a block still being written");
    }
}
