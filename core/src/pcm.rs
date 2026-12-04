//! PCM the voice pipeline speaks: 16 kHz mono, little-endian, and the WAV wrapper providers expect.
//! Shared by the phone and the computer; the voice models all take this rate.

/// Sample rate (Hz) of the mic stream and every voice model input.
pub const MIC_RATE: u32 = 16_000;

/// Wrap mono i16 LE PCM at [`MIC_RATE`] in a 44-byte WAV header.
pub fn wav(pcm: &[u8]) -> Vec<u8> {
    let len = pcm.len() as u32;
    let mut w = Vec::with_capacity(44 + pcm.len());
    for part in [&b"RIFF"[..], &(36 + len).to_le_bytes(), b"WAVEfmt ", &16u32.to_le_bytes(), &1u16.to_le_bytes(),
        &1u16.to_le_bytes(), &MIC_RATE.to_le_bytes(), &(MIC_RATE * 2).to_le_bytes(), &2u16.to_le_bytes(),
        &16u16.to_le_bytes(), b"data", &len.to_le_bytes(), pcm]
    {
        w.extend_from_slice(part);
    }
    w
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wav_header() {
        let w = wav(&[1, 0, 2, 0]);
        assert_eq!(w.len(), 48);
        assert_eq!(&w[..4], b"RIFF");
        assert_eq!(u32::from_le_bytes([w[4], w[5], w[6], w[7]]), 40);
        assert_eq!(u32::from_le_bytes([w[24], w[25], w[26], w[27]]), MIC_RATE);
        assert_eq!(&w[44..], &[1, 0, 2, 0]);
    }
}
