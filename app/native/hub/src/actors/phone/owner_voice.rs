//! The owner's voice: checks for the glasses (they can't run the model), follow-ups, enrolment takes.
use std::sync::atomic::AtomicU32;
use sora_core::ureq_http::UreqHttp;
use sora_core::voice::{self, Embed, Voiceprint};
use sora_core::speech;
use super::MODEL_READY;
use super::view::{log, set_heard};

pub(super) fn verify_glasses(frames: usize, feats: &str, vp: &str) -> Result<f32, String> {
    use base64::Engine;
    let vp = Voiceprint::from_json(vp).ok_or("voiceprint rusak")?;
    let b = base64::engine::general_purpose::STANDARD.decode(feats).map_err(|e| e.to_string())?;
    let f = voice::dequantize(&b);
    if f.len() != frames * voice::MELS || frames < voice::MIN_FRAMES {
        return Err("fitur suara rusak".into());
    }
    let m = MODEL_READY.get().ok_or("model suara belum siap")?;
    let e = m.lock().map_err(|e| e.to_string())?.embed_features(&f, frames)?;
    Ok(voice::cosine(&voice::normalize(e), &vp.emb))
}


/// A follow-up in the open conversation: all of `pcm` when its best part sounds like the owner (or there is no
/// voiceprint / model yet), else None.
pub(super) fn owner_follow_up(pcm: Vec<i16>, vp: Option<&Voiceprint>) -> Option<Vec<i16>> {
    let (Some(v), Some(m)) = (vp, MODEL_READY.get()) else { return Some(pcm) };
    let scores = m.lock().ok()?.owner_parts(&pcm, v).1;
    let ok = crate::actors::barge::owner_follow_up(&scores, v.threshold);
    let sc: Vec<String> = scores.iter().map(|x| format!("{x:.2}")).collect();
    log(format!("suara lanjutan: skor [{}] (ambang {:.2}) → {}", sc.join(" "), v.threshold, if ok { "pemilik" } else { "bukan pemilik" }));
    ok.then_some(pcm)
}

/// The owner's parts of `pcm` (all of it without a voiceprint or before the model has loaded).
pub(super) fn owner_audio(pcm: Vec<i16>, vp: Option<&Voiceprint>) -> Option<Vec<i16>> {
    let (Some(v), Some(m)) = (vp, MODEL_READY.get()) else { return Some(pcm) };
    let (keep, scores) = m.lock().ok()?.owner_parts(&pcm, v);
    let sc: Vec<String> = scores.iter().map(|x| format!("{x:.2}")).collect();
    let kept = scores.iter().filter(|&&x| x >= v.threshold).count();
    log(format!("suara: skor [{}] (ambang {:.2}) → {kept}/{} bagian pemilik", sc.join(" "), v.threshold, scores.len()));
    (!keep.is_empty()).then_some(keep)
}


/// One voice-setup take: it counts only if it says the line on screen (like the desktop's). The error is the
/// screen's code (`PhoneView::enroll_error`) and the log line.
pub(super) fn enroll_take(http: &UreqHttp, stt: &sora_core::Endpoint, line: &str, pcm: &[i16], seq: &AtomicU32) -> Result<Vec<f32>, (&'static str, String)> {
    let failed = |e: String| ("failed", format!("rekam suara gagal: {e}"));
    let t0 = std::time::Instant::now();
    let heard = speech::transcribe(http, stt, pcm, Some(line)).map_err(failed)?;
    // the step after each take felt slow: where the time goes
    log(format!("⏱ rekam suara: STT {:.1} s, rekaman {:.1} s", t0.elapsed().as_secs_f32(), pcm.len() as f32 / protocol::MIC_RATE as f32));
    set_heard(&heard, seq);
    if !sora_core::text::said(&heard, line) {
        return Err(("mismatch", format!("rekam suara: dengar \"{heard}\", bukan \"{line}\" → ulangi")));
    }
    let model = MODEL_READY.get().ok_or_else(|| failed("model suara belum siap".into()))?;
    let t1 = std::time::Instant::now();
    let e = model.lock().map_err(|e| failed(e.to_string()))?.embed(pcm).map_err(failed);
    log(format!("⏱ rekam suara: model suara {:.1} s", t1.elapsed().as_secs_f32()));
    e
}

