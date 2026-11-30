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
            .map(String::from)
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
    without_ui(t)
        .lines()
        .map(|l| l.trim_start_matches(|c: char| c == '#' || c == '-' || c == '>' || c.is_whitespace()))
        .filter(|l| !l.is_empty() && !l.starts_with("http"))
        .map(|l| l.replace(['*', '`', '_'], ""))
        .collect::<Vec<_>>()
        .join(". ")
        .replace("..", ".")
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
