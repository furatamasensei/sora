//! The phone's barge-in pieces that don't touch AAudio, so they test on the computer too.

use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

/// One sound waiting for the speaker stream (24 kHz mono): a reply, the chime, an onboarding clip.
#[derive(Default)]
pub struct Queue {
    pub q: Mutex<VecDeque<i16>>,
    closed: AtomicBool,
}

impl Queue {
    /// Cuts the sound now; it leaves the mix on the next callback.
    pub fn close(&self) {
        self.closed.store(true, Ordering::Relaxed);
        self.q.lock().unwrap_or_else(|e| e.into_inner()).clear();
    }
}

/// The next `frames` samples of every open sound added up (clipped to i16); closed sounds leave the list.
pub fn mix(outs: &mut Vec<Arc<Queue>>, frames: usize) -> Vec<i16> {
    outs.retain(|o| !o.closed.load(Ordering::Relaxed));
    let mut m = vec![0i32; frames];
    for o in outs.iter() {
        let mut q = o.q.lock().unwrap_or_else(|e| e.into_inner());
        let n = q.len().min(frames);
        m.iter_mut().zip(q.drain(..n)).for_each(|(d, s)| *d += s as i32);
    }
    m.into_iter().map(|v| v.clamp(i16::MIN as i32, i16::MAX as i32) as i16).collect()
}

/// Speech over Sora's reply cuts it once it has 0.3 s of voice (not counting the pre-roll or pauses: a 100 ms leak
/// of the reply must not do it) and only if it began while Sora was already talking (a sound in the room that
/// started before the reply is not a cut-in). With nothing playing it is an ordinary turn.
pub fn cut_in(reply_audible: bool, begun_over_reply: bool, voiced_samples: usize) -> bool {
    reply_audible && begun_over_reply && voiced_samples >= protocol::MIC_RATE as usize * 3 / 10
}

/// A follow-up in an open conversation counts when its best part sounds like the owner; then the whole utterance
/// goes on (dropping its low-scoring parts cut sentences in half: seen [0.30 0.63] → only the end transcribed).
/// Measured today: the owner's utterances 34/35 pass at 0.44, other voices (Sora's clips, echo) 0/40, max 0.28.
pub fn owner_follow_up(scores: &[f32], threshold: f32) -> bool {
    scores.iter().any(|&s| s >= threshold)
}

/// How long the owner's verified voice (a wake or a follow-up that passed the check) stands for what they say next,
/// as on the desktop. Seen on the phone: the owner's command 7 s after a wake scored [0.37 0.40] against 0.49 and was
/// dropped, so Sora had to be called twice.
pub const OWNER_TRUST: std::time::Duration = std::time::Duration::from_secs(20);

/// The trust once Sora's reply has ended: an owner's turn (not an echo) counts [`OWNER_TRUST`] from the reply's end,
/// not from the check. Measured on the phone: a 34 s reply used up the 20 s, and the owner's next question scored
/// [0.15 0.40] against 0.48 and was dropped without a word (voice mode looked stuck listening).
pub fn trust_after_reply(owner_turn: bool, still_talking: bool, now: std::time::Instant, was: Option<std::time::Instant>) -> Option<std::time::Instant> {
    if owner_turn && still_talking { Some(now + OWNER_TRUST) } else { was }
}

/// How many bytes of `text` she has said at `part` (0..1) of its letters and digits (what the voice's transcript
/// counts; markdown marks are not said), to the end of the word.
pub fn upto(text: &str, part: f32) -> usize {
    let total = text.chars().filter(|c| c.is_alphanumeric()).count();
    let want = (total as f32 * part.clamp(0.0, 1.0)).ceil() as usize;
    if want == 0 {
        return 0;
    }
    let mut n = 0;
    for (i, c) in text.char_indices() {
        if n >= want {
            return text[i..].find(char::is_whitespace).map_or(text.len(), |j| i + j);
        }
        n += c.is_alphanumeric() as usize;
    }
    text.len()
}

/// Audio bytes per letter or digit of a spoken reply (24 kHz PCM16): measured 11.25 s for 154 of them.
const BYTES_PER_LETTER: usize = 3506;

/// How much (0..1) of a reply with `letters` letters and digits she has said once the speaker played `played` bytes,
/// `written` handed over so far (`all`: the stream ended, so that is its length; before, the usual pace estimates it).
pub fn said_share(played: usize, written: usize, all: bool, letters: usize) -> f32 {
    let total = if all { written } else { written.max(letters * BYTES_PER_LETTER) };
    if total == 0 { 0.0 } else { (played as f32 / total as f32).min(1.0) }
}

/// The reply's text as far as `part` of it is said, by whole words, its open bold or code closed (a lone `**` showed
/// as two stars until its closing half came).
pub fn shown_part(text: &str, part: f32) -> String {
    let mut s = text[..upto(text, part)].to_string();
    if s.matches("**").count() % 2 == 1 {
        s.push_str("**");
    }
    if s.matches('`').count() % 2 == 1 {
        s.push('`');
    }
    s
}

/// A follow-up skips the voice check while the owner was verified within [`OWNER_TRUST`]. Never a cut-in: those
/// begin over Sora's own voice, and her reply leaking past the echo canceller was answered as a command (a loop).
pub fn trusted_follow_up(verified_until: Option<std::time::Instant>, now: std::time::Instant, cut_in: bool) -> bool {
    !cut_in && verified_until.is_some_and(|t| now < t)
}

/// Whether the phone's mic is open: while the app is in front (the hotword DSP can't share the mic otherwise) and the
/// phone is the brain (not linked to the glasses) or recording the voice; an assistant session (the gesture) opens it
/// regardless of both.
pub fn ear_on(front: bool, ear: bool, enroll: bool, assist: bool) -> bool {
    (front || assist) && (ear || enroll || assist)
}

/// "makasih", "terima kasih Sora": the owner is done; after the reply the conversation closes.
pub fn is_thanks(text: &str) -> bool {
    let t = text.to_lowercase();
    let w: Vec<&str> = t.split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).collect();
    w.len() <= 4 && (w.iter().any(|x| ["makasih", "makasi", "thanks", "thank", "trims"].contains(x)) || w.windows(2).any(|p| p == ["terima", "kasih"]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;

    #[test]
    fn the_mic_opens_only_for_voice_mode_the_card_or_the_voice_setup() {
        assert!(!ear_on(true, false, false, false), "text mode (the chat's default): closed even in front, no wake word");
        assert!(ear_on(true, true, false, false), "voice mode in the app");
        assert!(!ear_on(false, true, false, false), "voice mode never listens in the background");
        assert!(ear_on(true, false, true, false), "recording the voice");
        assert!(ear_on(false, false, false, true), "an assistant session: any app in front, glasses linked or not");
    }

    #[test]
    fn a_verified_owner_is_trusted_for_a_while_but_never_over_sora() {
        let now = std::time::Instant::now();
        let until = Some(now + OWNER_TRUST);
        assert!(trusted_follow_up(until, now, false), "right after the wake");
        assert!(!trusted_follow_up(until, now + OWNER_TRUST, false), "the window ran out");
        assert!(!trusted_follow_up(None, now, false), "never verified");
        assert!(!trusted_follow_up(until, now, true), "a cut-in over Sora is always checked");
    }

    #[test]
    fn the_owner_stays_trusted_after_a_long_reply_but_not_after_an_echo_or_a_closed_talk() {
        let (verified, end) = (std::time::Instant::now(), std::time::Instant::now() + std::time::Duration::from_secs(34));
        let was = Some(verified + OWNER_TRUST);
        let after = trust_after_reply(true, true, end, was);
        assert!(trusted_follow_up(after, end + std::time::Duration::from_secs(5), false), "5 s after a 34 s reply");
        assert_eq!(trust_after_reply(false, true, end, was), was, "an echo of Sora earns nothing");
        assert_eq!(trust_after_reply(true, false, end, was), was, "the talk closed (\"makasih\")");
    }

    #[test]
    fn the_text_keeps_up_with_the_voice_by_whole_words() {
        let t = "Oke, **kita** bahas.

- Satu";
        assert_eq!(upto(t, 0.0), 0, "nothing said yet");
        assert_eq!(&t[..upto(t, 0.1)], "Oke,", "a word is never cut in half");
        assert_eq!(&t[..upto(t, 0.4)], "Oke, **kita**", "markdown marks are not counted as said");
        assert_eq!(upto(t, 1.0), t.len());
        assert_eq!(upto("", 0.5), 0);
        assert_eq!(shown_part("**Cari user:** mulai `dari` dekat", 0.15), "**Cari**", "bold closed while it is still being said");
        assert_eq!(shown_part("pakai `git push` dulu", 0.4), "pakai `git`");
    }

    #[test]
    fn the_text_follows_the_audio_played_not_the_transcript() {
        assert_eq!(said_share(0, 0, false, 100), 0.0);
        let est = 100 * BYTES_PER_LETTER;
        assert_eq!(said_share(est / 4, est / 2, false, 100), 0.25, "before the stream ends: the usual pace");
        assert_eq!(said_share(1000, 4000, true, 100), 0.25, "after: the real length");
        assert_eq!(said_share(5000, 4000, true, 100), 1.0);
    }

    #[test]
    fn mix_sums_and_drops_closed() {
        let (a, b) = (Arc::new(Queue::default()), Arc::new(Queue::default()));
        a.q.lock().unwrap().extend([1000, 1000, 1000]);
        b.q.lock().unwrap().extend([2000, 32_000]);
        let mut outs = vec![a.clone(), b.clone()];
        assert_eq!(mix(&mut outs, 4), [3000, i16::MAX, 1000, 0], "summed, clipped, zeros once empty");
        a.close();
        mix(&mut outs, 1);
        assert_eq!(outs.len(), 1, "a closed sound leaves the mix");
        assert!(a.q.lock().unwrap().is_empty(), "closing cuts what was queued");
    }

    /// Seen on the phone: a 100 ms leak of the reply opened the VAD and the pre-roll plus silence made up the rest
    /// of the 0.6 s; a sound in the room that began before Sora spoke cut it the moment it did.
    #[test]
    fn cut_needs_300ms_of_voice_begun_over_the_reply() {
        let v = protocol::MIC_RATE as usize * 3 / 10;
        assert!(cut_in(true, true, v));
        assert!(!cut_in(true, true, protocol::MIC_RATE as usize / 10), "a 100 ms leak is not speech");
        assert!(!cut_in(true, false, v * 5), "speech that began before the reply is not a cut-in");
        assert!(!cut_in(false, true, v * 5), "nothing playing: an ordinary turn, not a barge-in");
    }

    #[test]
    fn follow_up_passes_on_its_best_part() {
        assert!(owner_follow_up(&[0.30, 0.63], 0.44), "the owner's sentence with a weak first part");
        assert!(!owner_follow_up(&[0.20, 0.15, 0.20, 0.15, 0.26], 0.44), "Sora's clip from the laptop speaker");
        assert!(!owner_follow_up(&[], 0.44));
    }

    #[test]
    fn thanks_closes_but_a_question_with_it_does_not() {
        for t in ["Makasih.", "Oke, terima kasih.", "makasih Sora", "Thanks!"] {
            assert!(is_thanks(t), "{t}");
        }
        for t in ["Makasih, terus kalau mobil gimana caranya?", "Kalau mobil gimana?", "Terima"] {
            assert!(!is_thanks(t), "{t}");
        }
    }
}
