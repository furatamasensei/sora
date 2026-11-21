//! Sample-rate conversion for the audio paths (mic to 16 kHz, replies to the speaker's rate, the echo reference).

/// Linear resampler that keeps its phase across calls (a stream arrives in pieces). Downsampling low-passes first
/// (windowed sinc): what lies above the new Nyquist would otherwise fold back as audible noise (measured in the test).
pub struct Resampler {
    step: f64,
    pos: f64,
    last: f32,
    taps: Vec<f32>,
    /// The input's last `taps.len() - 1` samples, so the filter runs across piece seams.
    hist: Vec<f32>,
}

impl Resampler {
    pub fn new(from_hz: u32, to_hz: u32) -> Self {
        let step = from_hz as f64 / to_hz.max(1) as f64;
        let taps = if step > 1.0 { lowpass(0.45 / step, 63) } else { Vec::new() };
        let hist = vec![0.0; taps.len().saturating_sub(1)];
        Self { step, pos: 0.0, last: 0.0, taps, hist }
    }

    pub fn process(&mut self, input: &[f32]) -> Vec<f32> {
        let filtered;
        let input = if self.taps.is_empty() {
            input
        } else {
            let n = self.hist.len();
            self.hist.extend_from_slice(input);
            filtered = (0..input.len()).map(|i| self.taps.iter().zip(&self.hist[i..=i + n]).map(|(t, x)| t * x).sum()).collect::<Vec<f32>>();
            self.hist.drain(..input.len());
            &filtered[..]
        };
        let mut out = Vec::with_capacity((input.len() as f64 / self.step) as usize + 1);
        // sample i of this piece; -1 is the previous piece's last
        let at = |i: isize| if i < 0 { self.last } else { input[i as usize] };
        // position p (in this piece's samples) interpolates between samples floor(p)-1 and floor(p): one sample of
        // delay, so the previous piece's last sample bridges the seam
        while self.pos < input.len() as f64 {
            let i = self.pos.floor() as isize - 1;
            let t = (self.pos - self.pos.floor()) as f32;
            let (a, b) = (at(i), at(i + 1));
            out.push(a + (b - a) * t);
            self.pos += self.step;
        }
        self.pos -= input.len() as f64;
        if let Some(&l) = input.last() {
            self.last = l;
        }
        out
    }
}

/// Blackman-windowed sinc low-pass, `cutoff` in cycles per sample, unity gain at DC.
fn lowpass(cutoff: f64, n: usize) -> Vec<f32> {
    let m = (n - 1) as f64;
    let h: Vec<f64> = (0..n)
        .map(|i| {
            let x = i as f64 - m / 2.0;
            let sinc = if x == 0.0 { 2.0 * cutoff } else { (2.0 * std::f64::consts::PI * cutoff * x).sin() / (std::f64::consts::PI * x) };
            let a = 2.0 * std::f64::consts::PI * i as f64 / m;
            sinc * (0.42 - 0.5 * a.cos() + 0.08 * (2.0 * a).cos())
        })
        .collect();
    let sum: f64 = h.iter().sum();
    h.iter().map(|v| (v / sum) as f32).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resample_48k_to_16k_keeps_length_ratio() {
        let mut r = Resampler::new(48_000, 16_000);
        let n: usize = (0..10).map(|_| r.process(&[0.1; 480]).len()).sum();
        assert!((1599..=1601).contains(&n), "{n}");
    }

    #[test]
    fn resample_16k_to_48k_triples() {
        let mut r = Resampler::new(24_000, 48_000);
        let n: usize = (0..10).map(|_| r.process(&[0.1; 240]).len()).sum();
        assert!((4799..=4801).contains(&n), "{n}");
    }

    #[test]
    fn resample_keeps_dc() {
        let mut r = Resampler::new(44_100, 16_000);
        r.process(&[0.5; 441]);
        assert!(r.process(&[0.5; 441]).iter().all(|&v| (v - 0.5).abs() < 1e-6));
    }

    /// RMS of a `hz` tone at 48 kHz after resampling to 16 kHz (the first 100 ms skipped: filter warm-up).
    fn rms_after(hz: f32) -> f32 {
        let mut r = Resampler::new(48_000, 16_000);
        let x: Vec<f32> = (0..48_000).map(|i| (2.0 * std::f32::consts::PI * hz * i as f32 / 48_000.0).sin()).collect();
        let y: Vec<f32> = x.chunks(480).flat_map(|c| r.process(c)).skip(1600).collect();
        (y.iter().map(|v| v * v).sum::<f32>() / y.len() as f32).sqrt()
    }

    #[test]
    fn downsampling_blocks_what_would_alias() {
        // above 8 kHz can't exist at 16 kHz: unfiltered, a 12 kHz tone folds back to an audible 4 kHz
        let (speech, alias) = (rms_after(1_000.0), rms_after(12_000.0));
        eprintln!("1 kHz {speech:.3}, 12 kHz {alias:.4}");
        assert!(speech > 0.65, "speech band must pass ({speech})");
        assert!(alias < 0.707 * 0.03, "12 kHz must be ≥30 dB down ({alias})");
    }
}
