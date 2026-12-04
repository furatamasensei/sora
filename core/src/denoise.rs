//! Noise cancelling for the mic stream: RNNoise (via nnnoiseless) strips fans, hum, keyboard and room
//! noise, and its neural VAD says how likely each 10 ms is a human voice. RNNoise runs at 48 kHz, so the
//! 16 kHz stream goes up 3× (linear) and back down (average of 3, a crude low-pass against aliasing).
use nnnoiseless::DenoiseState;

const UP: usize = 3;

pub struct Denoiser {
    st: Box<DenoiseState<'static>>,
    buf: Vec<f32>,
    last: f32,
    /// Voice probability 0..1: jumps up instantly, decays ~65%/100 ms so it doesn't flicker between words.
    pub voice: f32,
}

impl Default for Denoiser {
    fn default() -> Self {
        Self { st: DenoiseState::new(), buf: vec![], last: 0.0, voice: 0.0 }
    }
}

impl Denoiser {
    /// Cleans 16 kHz samples; returns as many as complete 10 ms frames allow (the rest waits for the next call).
    pub fn push(&mut self, s: &[i16]) -> Vec<i16> {
        for &v in s {
            let v = v as f32;
            for k in 1..=UP {
                self.buf.push(self.last + (v - self.last) * k as f32 / UP as f32);
            }
            self.last = v;
        }
        let n = DenoiseState::FRAME_SIZE;
        let mut out = vec![];
        let mut frame = vec![0.0; n];
        let mut used = 0;
        while self.buf.len() - used >= n {
            let p = self.st.process_frame(&mut frame, &self.buf[used..used + n]);
            self.voice = p.max(self.voice * 0.9);
            out.extend(frame.chunks_exact(UP).map(|c| (c.iter().sum::<f32>() / UP as f32).clamp(-32768.0, 32767.0) as i16));
            used += n;
        }
        self.buf.drain(..used);
        out
    }
}

/// Share (0..1) of 10 ms frames RNNoise hears as a human voice, on a fresh denoiser.
pub fn voice_share(pcm: &[i16]) -> f32 {
    let mut d = Denoiser::default();
    let (mut voiced, mut n) = (0usize, 0usize);
    for chunk in pcm.chunks(160) {
        d.push(chunk);
        n += 1;
        voiced += usize::from(d.voice > 0.5);
    }
    voiced as f32 / n.max(1) as f32
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rms(s: &[i16]) -> f32 {
        (s.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / s.len() as f32).sqrt()
    }

    #[test]
    fn keeps_length_and_suppresses_noise() {
        let mut d = Denoiser::default();
        let mut x = 1u32;
        // 2 s of white noise, fed in odd-sized chunks like a live mic delivers.
        let noise: Vec<i16> = (0..32_000)
            .map(|_| {
                x = x.wrapping_mul(1_103_515_245).wrapping_add(12_345);
                ((x >> 16) as i16) / 8
            })
            .collect();
        let out: Vec<i16> = noise.chunks(777).flat_map(|c| d.push(c)).collect();
        assert!(noise.len() - out.len() < 160, "{} vs {}", out.len(), noise.len());
        let tail = &out[out.len() / 2..];
        assert!(rms(tail) < rms(&noise) * 0.3, "{} vs {}", rms(tail), rms(&noise));
        assert!(d.voice < 0.5, "noise taken for voice: {}", d.voice);
    }
}

#[cfg(test)]
mod speech_tests {
    use super::*;

    #[test]
    fn real_speech_opens_a_gated_turn() {
        // an onboarding clip: 24 kHz speech, taken down to 16 kHz (2 of every 3 samples is enough for this check)
        let raw = include_bytes!("../../app/assets/onboarding/id/assistant.pcm");
        let s24: Vec<i16> = raw.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
        let pcm: Vec<i16> = s24.iter().enumerate().filter(|(i, _)| i % 3 != 2).map(|(_, &v)| v).collect();
        let (mut d, mut v) = (Denoiser::default(), crate::vad::Vad::default());
        let (mut opened, mut maxp, mut maxrms) = (false, 0f32, 0f32);
        for slice in pcm.chunks(320) {
            d.push(slice);
            v.set_voice(d.voice);
            v.push(slice);
            maxp = maxp.max(d.voice);
            maxrms = maxrms.max((slice.iter().map(|&x| (x as f32).powi(2)).sum::<f32>() / slice.len() as f32).sqrt());
            opened |= v.speaking();
        }
        assert!(opened, "speech never opened a turn: max p {maxp}, max rms {maxrms}, share {}", voice_share(&pcm));
    }
}
