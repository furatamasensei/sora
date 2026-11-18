//! Owner voice check on computers: WeSpeaker ResNet34 (VoxCeleb) through ONNX Runtime. Features,
//! parts and voiceprints are shared with the other devices (`yui_core::voice`).
use ort::{session::Session, value::TensorRef};
pub use yui_core::voice::{cosine, Embed, Voiceprint, PART};

const MODEL: &[u8] = include_bytes!("../models/wespeaker_en_voxceleb_resnet34.onnx");

pub struct Speaker {
    session: Session,
}

impl Speaker {
    pub fn load() -> Result<Self, String> {
        let err = |e: &dyn std::fmt::Display| format!("model suara gagal dimuat: {e}");
        let env = ort::init().build().map_err(|e| err(&e))?;
        let session = Session::builder(&env).map_err(|e| err(&e))?.commit_from_memory(MODEL).map_err(|e| err(&e))?;
        Ok(Self { session })
    }
}

impl Embed for Speaker {
    fn embed_features(&mut self, feats: &[f32], frames: usize) -> Result<Vec<f32>, String> {
        let t = TensorRef::from_array_view(([1usize, frames, yui_core::voice::MELS], feats)).map_err(|e| e.to_string())?;
        let out = self.session.run(ort::inputs!["feats" => t]).map_err(|e| e.to_string())?;
        let (_, e) = out["embs"].try_extract_tensor::<f32>().map_err(|e| e.to_string())?;
        Ok(e.to_vec())
    }
}

/// The voiceprint file, next to the app's other outputs.
fn path() -> std::path::PathBuf {
    std::path::PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".into())).join("esp32-checker/voiceprint.json")
}

pub fn load_voiceprint() -> Option<Voiceprint> {
    Voiceprint::from_json(&std::fs::read_to_string(path()).ok()?)
}

pub fn save_voiceprint(v: &Voiceprint) -> Result<(), String> {
    let p = path();
    if let Some(d) = p.parent() {
        let _ = std::fs::create_dir_all(d);
    }
    std::fs::write(p, v.to_json()).map_err(|e| e.to_string())
}

pub fn forget_voiceprint() {
    let _ = std::fs::remove_file(path());
}

#[cfg(test)]
mod tests {
    use super::*;
    use yui_core::voice::{dequantize, features, normalize, quantize};

    /// The phone runs the same model through tract, and the glasses send quantized features: both must
    /// give the voiceprint ONNX Runtime gives. Clip: `SORA_TEST_PCM` (16 kHz mono s16le), else a synthetic
    /// voiced sweep. Slow (loads the model twice): `cargo test -p yui-host -- --ignored`.
    #[test]
    #[ignore]
    fn tract_and_quantized_features_match_ort() {
        let pcm: Vec<i16> = match std::env::var("SORA_TEST_PCM") {
            Ok(p) => std::fs::read(p).unwrap().chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect(),
            Err(_) => (0..24000).map(|i| {
                let t = i as f32 / 16000.0;
                let f0 = 120.0 + 40.0 * (t * 3.0).sin();
                ((1..8).map(|h| (t * f0 * h as f32 * std::f32::consts::TAU).sin() / h as f32).sum::<f32>() * 5000.0) as i16
            }).collect(),
        };
        let (f, n) = features(&pcm);
        let mut ort = Speaker::load().unwrap();
        let mut tract = yui_core::voice::Tract::load(MODEL).unwrap();
        let a = normalize(ort.embed_features(&f, n).unwrap());
        let b = normalize(tract.embed_features(&f, n).unwrap());
        let q = normalize(tract.embed_features(&dequantize(&quantize(&f)), n).unwrap());
        let (ab, aq) = (cosine(&a, &b), cosine(&a, &q));
        eprintln!("cosine ort/tract {ab:.5}, ort/quantized {aq:.5}");
        assert!(ab > 0.999, "{ab}");
        assert!(aq > 0.98, "{aq}");
    }
}
