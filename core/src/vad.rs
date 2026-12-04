//! Energy-based voice activity detection on the always-on mic stream: cuts it into utterances that
//! end after a pause, like a smart speaker. Noise floor adapts so a fan or room hum doesn't count as speech.
use crate::pcm::MIC_RATE;
use std::collections::VecDeque;

const FRAME: usize = MIC_RATE as usize / 50; // 20 ms
const START_FRAMES: usize = 4; // 80 ms of voice opens an utterance
// 1.5 s of silence closes it (submit): at 800 ms the owner felt rushed, a breath mid-thought sent the sentence
const END_FRAMES: usize = 75;
const HELD_END_FRAMES: usize = 100; // 2 s for a held turn (`hold`)
const KEEP_TAIL_FRAMES: usize = 10; // keep 200 ms of the trailing silence so the last word isn't clipped
const PRE_ROLL: usize = MIC_RATE as usize * 3 / 10; // 300 ms before the trigger, catches the first syllable
const MAX: usize = MIC_RATE as usize * 15;
const RECENT_FRAMES: usize = 150; // 3 s
const MIN_VOICED_FRAMES: usize = 15; // < 300 ms of voice = click/cough, dropped

pub struct Utterance {
    pub pcm: Vec<i16>,
    /// Seconds between the end of speech and now (the silence that closed the utterance).
    pub tail_secs: f32,
}

#[derive(Default)]
pub struct Vad {
    noise: f32,
    frame: Vec<i16>,
    pre: VecDeque<i16>,
    speech: Vec<i16>,
    in_speech: bool,
    voiced_run: usize,
    silent_run: usize,
    voiced_total: usize,
    held: bool,
    /// A speech detector's probability for the frames being pushed (the phone's RNNoise), when there is one.
    voice: Option<f32>,
    /// The last 3 s of frame levels, always kept: their quiet end is the background (music) right now.
    recent: VecDeque<f32>,
}

impl Vad {
    /// Adapted background level (frame RMS).
    pub fn noise(&self) -> f32 {
        self.noise
    }

    /// How likely the samples pushed next are a human voice (0..1); kept until changed.
    pub fn set_voice(&mut self, p: f32) {
        self.voice = Some(p);
    }

    pub fn speaking(&self) -> bool {
        self.in_speech
    }

    /// The turn in progress waits for a longer pause before it ends (the owner cut Sora off and keeps talking).
    pub fn hold(&mut self) {
        self.held = self.in_speech;
    }

    /// Samples of actual voice in the utterance in progress (no pre-roll or pauses; 0 when silent).
    pub fn voiced(&self) -> usize {
        if self.in_speech { self.voiced_total * FRAME } else { 0 }
    }

    /// Speech so far of the utterance in progress (empty when silent).
    pub fn current(&self) -> &[i16] {
        if self.in_speech { &self.speech } else { &[] }
    }

    pub fn push(&mut self, samples: &[i16]) -> Vec<Utterance> {
        let mut out = vec![];
        for &s in samples {
            self.frame.push(s);
            if self.frame.len() == FRAME {
                let f = std::mem::take(&mut self.frame);
                out.extend(self.on_frame(&f));
            }
        }
        out
    }

    /// The 20th percentile of the recent frame levels: the background (music, a fan) right now.
    pub fn background(&self) -> f32 {
        let mut v: Vec<f32> = self.recent.iter().copied().collect();
        v.sort_by(f32::total_cmp);
        v.get(v.len() / 5).copied().unwrap_or(0.0)
    }

    fn on_frame(&mut self, f: &[i16]) -> Option<Utterance> {
        let rms = (f.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / f.len() as f32).sqrt();
        if self.noise == 0.0 {
            self.noise = rms;
        }
        // 3x the floor and at least 1200: at 2.5x/600 room noise and far-off talk kept opening utterances;
        // the owner's speech peaked at 1876–8010 (100 ms RMS) in the logged clips.
        // With a speech detector, loudness alone no longer opens a turn (music, white noise), so the loudness bar drops
        // to 1.5x: music lifts the floor, and the owner talking over it is ~2x, not 3x.
        self.recent.push_back(rms);
        if self.recent.len() > RECENT_FRAMES {
            self.recent.pop_front();
        }
        let voiced = match self.voice {
            // RNNoise also hears sung vocals as a voice, and the slow floor never caught up with music, so a turn
            // opened on a song ran to the 15 s cap. The background is the quiet end of the last 3 s instead (speech
            // has gaps, music hardly any): the owner over the music is louder than it, the music alone is not.
            Some(p) => p > 0.5 && rms > (self.background() * 2.0).max(1200.0),
            None => rms > (self.noise * 3.0).max(1200.0),
        };
        if voiced {
            self.voiced_run += 1;
            self.silent_run = 0;
        } else {
            self.silent_run += 1;
            self.voiced_run = 0;
        }
        if !self.in_speech {
            // Falls fast, rises slowly: a sudden voice can't lift the floor, a steady new hum can.
            let k = if rms < self.noise { 0.1 } else { 0.005 };
            self.noise += (rms - self.noise) * k;
            self.pre.extend(f);
            while self.pre.len() > PRE_ROLL {
                self.pre.pop_front();
            }
            if self.voiced_run >= START_FRAMES {
                self.in_speech = true;
                self.speech = self.pre.drain(..).collect();
                self.voiced_total = self.voiced_run;
            }
            return None;
        }
        self.speech.extend_from_slice(f);
        self.voiced_total += voiced as usize;
        let end = if self.held { HELD_END_FRAMES } else { END_FRAMES };
        if self.silent_run < end && self.speech.len() < MAX {
            return None;
        }
        let tail = self.silent_run;
        self.in_speech = false;
        self.held = false;
        self.silent_run = 0;
        self.voiced_run = 0;
        let mut pcm = std::mem::take(&mut self.speech);
        pcm.truncate(pcm.len() - tail.saturating_sub(KEEP_TAIL_FRAMES) * FRAME);
        (self.voiced_total >= MIN_VOICED_FRAMES).then(|| Utterance { pcm, tail_secs: tail as f32 * 0.02 })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn noise(n: usize) -> Vec<i16> {
        (0..n).map(|i| ((i * 7919) % 400) as i16 - 200).collect()
    }
    fn tone(n: usize) -> Vec<i16> {
        (0..n).map(|i| ((i as f32 * 0.2).sin() * 8000.0) as i16).collect()
    }
    const S: usize = MIC_RATE as usize;

    fn tone_at(n: usize, amp: f32) -> Vec<i16> {
        (0..n).map(|i| ((i as f32 * 0.2).sin() * amp) as i16).collect()
    }

    #[test]
    fn voice_gate_ignores_loud_non_voice() {
        let mut v = Vad::default();
        v.set_voice(0.1); // loud, but the speech detector hears no voice in it (music, white noise)
        assert!(v.push(&noise(S)).is_empty());
        assert!(v.push(&tone(S * 3)).is_empty());
        assert!(!v.speaking());
    }

    #[test]
    fn voice_gate_hears_speech_over_music_and_ends_on_its_pause() {
        let mut v = Vad::default();
        v.set_voice(0.9); // a song with vocals: RNNoise hears a voice in it all along
        // shortcut: the song's first ~0.6 s can open one short turn before the background catches up; the voice-share
        // check before STT is what drops that one
        v.push(&tone_at(S * 4, 3000.0));
        assert!(!v.speaking(), "the song alone holds no turn open");
        let mut turns = v.push(&tone_at(S, 9000.0)); // the owner talks over it
        assert!(v.speaking());
        turns.extend(v.push(&tone_at(S * 2, 3000.0))); // stops; the music goes on
        assert!(!v.speaking(), "their pause ends the turn though the music plays on");
        assert_eq!(turns.len(), 1);
    }

    #[test]
    fn one_utterance_after_pause() {
        let mut v = Vad::default();
        assert!(v.push(&noise(S)).is_empty());
        assert!(v.push(&tone(S)).is_empty());
        assert!(v.speaking());
        assert!(v.push(&noise(S)).is_empty(), "a 1 s breath does not end the turn");
        let u = v.push(&noise(S * 6 / 10));
        assert_eq!(u.len(), 1);
        let secs = u[0].pcm.len() as f32 / S as f32;
        assert!((1.3..1.6).contains(&secs), "{secs}"); // ~0.3 pre-roll + 1.0 voice + 0.2 tail
        assert!((u[0].tail_secs - 1.5).abs() < 0.05);
        assert!(!v.speaking());
    }

    #[test]
    fn short_click_is_ignored() {
        let mut v = Vad::default();
        v.push(&noise(S));
        v.push(&tone(S / 10));
        assert!(v.push(&noise(S * 2)).is_empty());
    }

    #[test]
    fn long_speech_is_cut_at_max() {
        let mut v = Vad::default();
        v.push(&noise(S));
        let u = v.push(&tone(S * 16));
        assert_eq!(u.len(), 1);
        assert!(u[0].pcm.len() <= MAX + FRAME);
    }

    /// After cutting Sora off the owner keeps talking: a 1.7 s pause must not end that turn (seen on the phone:
    /// "Ayo, sora" went out alone and the rest of the sentence came as a second command).
    #[test]
    fn held_turn_survives_a_pause() {
        let mut v = Vad::default();
        v.push(&noise(S));
        v.push(&tone(S));
        v.hold();
        assert!(v.push(&noise(S * 17 / 10)).is_empty(), "a 1.7 s pause ends a normal turn, not a held one");
        v.push(&tone(S));
        let u = v.push(&noise(S * 2));
        assert_eq!(u.len(), 1, "one turn with both halves");
        assert!(u[0].pcm.len() > S * 3, "{}", u[0].pcm.len());
        v.push(&tone(S));
        assert_eq!(v.push(&noise(S * 17 / 10)).len(), 1, "the next turn ends at the normal pause again");
    }
}
