//! Several mics hear the same sentence (the glasses' and the laptop's): answer it once, from the ear
//! nearest the user (the glasses) unless it barely heard it. An utterance waits (≤ WINDOW) only while
//! another ear is still mid-speech.
use std::time::{Duration, Instant};
use sora_core::vad::Utterance;

pub const GLASSES: usize = 0;
pub const LAPTOP: usize = 1;
pub const WINDOW: Duration = Duration::from_millis(300);
/// The glasses only outrank the laptop when they heard at least this share of its clarity: an echo or
/// junk they picked up must not displace a sentence the laptop clearly heard.
const GLASSES_FLOOR: f32 = 0.6;

pub use sora_core::claim::clarity;

#[derive(Default)]
pub struct Pick {
    held: Option<(usize, Utterance, f32, Instant)>,
}

impl Pick {
    /// A finished utterance from `ear`. Returns what to handle now (in order).
    pub fn offer(&mut self, ear: usize, u: Utterance, score: f32, other_speaking: bool, now: Instant) -> Vec<(usize, Utterance)> {
        match self.held.take() {
            // The same sentence from another ear: the glasses (nearest the mouth) win unless they barely
            // heard it — then what they caught is probably the laptop's echo, not the sentence.
            Some((e, h, s, _)) if e != ear => {
                let mine = if ear == GLASSES { score >= GLASSES_FLOOR * s } else { s < GLASSES_FLOOR * score };
                vec![if mine { (ear, u) } else { (e, h) }]
            }
            // Same ear again: the held one was a sentence of its own.
            Some((e, h, ..)) => vec![(e, h), (ear, u)],
            None if other_speaking => {
                self.held = Some((ear, u, score, now + WINDOW));
                vec![]
            }
            None => vec![(ear, u)],
        }
    }

    /// The other ear never finished in time: the held utterance goes ahead alone.
    pub fn expire(&mut self, now: Instant) -> Option<(usize, Utterance)> {
        if self.held.as_ref().is_some_and(|h| now >= h.3) { self.held.take().map(|(e, u, ..)| (e, u)) } else { None }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn u(n: usize) -> Utterance {
        Utterance { pcm: vec![0; n], tail_secs: 0.8 }
    }

    #[test]
    fn alone_goes_straight_through() {
        let mut p = Pick::default();
        let out = p.offer(LAPTOP, u(1), 3.0, false, Instant::now());
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].0, LAPTOP);
    }

    #[test]
    fn laptop_wins_when_the_glasses_barely_heard_it() {
        // An echo/junk pickup must not steal a sentence the laptop heard clearly.
        let (mut p, t) = (Pick::default(), Instant::now());
        p.offer(LAPTOP, u(1), 5.0, true, t);
        let out = p.offer(GLASSES, u(2), 1.0, false, t);
        assert_eq!((out[0].0, out[0].1.pcm.len()), (LAPTOP, 1));
    }

    #[test]
    fn held_until_window_ends() {
        let (mut p, t) = (Pick::default(), Instant::now());
        assert!(p.offer(LAPTOP, u(1), 2.0, true, t).is_empty());
        assert!(p.expire(t + Duration::from_millis(299)).is_none());
        assert_eq!(p.expire(t + WINDOW).map(|x| x.0), Some(LAPTOP));
    }

    #[test]
    fn tie_goes_to_glasses() {
        let (mut p, t) = (Pick::default(), Instant::now());
        p.offer(LAPTOP, u(1), 4.0, true, t);
        assert_eq!(p.offer(GLASSES, u(2), 4.0, false, t)[0].0, GLASSES);
    }

    #[test]
    fn glasses_win_when_they_still_heard_it_clearly() {
        let (mut p, t) = (Pick::default(), Instant::now());
        p.offer(LAPTOP, u(1), 5.0, true, t);
        assert_eq!(p.offer(GLASSES, u(2), 4.0, false, t)[0].0, GLASSES);

        // And the other order: the laptop arriving later does not unseat the glasses.
        let mut q = Pick::default();
        q.offer(GLASSES, u(1), 4.0, true, t);
        assert_eq!(q.offer(LAPTOP, u(2), 5.0, false, t + Duration::from_millis(100))[0].0, GLASSES);
    }

    #[test]
    fn same_ear_twice_keeps_both() {
        let (mut p, t) = (Pick::default(), Instant::now());
        p.offer(GLASSES, u(1), 4.0, true, t);
        let out = p.offer(GLASSES, u(2), 4.0, false, t);
        assert_eq!(out.iter().map(|x| x.1.pcm.len()).collect::<Vec<_>>(), vec![1, 2]);
    }
}
