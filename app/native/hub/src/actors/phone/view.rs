//! The phone's `PhoneView` for the UI, and its log (the screen's last lines and logcat).
use crate::signals::PhoneView;
use std::sync::atomic::{AtomicU32, Ordering};
use sora_core::voice::ENROLL_TAKES;
use super::{VIEW};

pub(super) fn snapshot(v: &PhoneView) -> PhoneView {
    PhoneView {
        ai_missing: v.ai_missing.clone(),
        listen: v.listen.clone(),
        wake: v.wake.clone(),
        providers: v.providers.clone(),
        has_tts: v.has_tts,
        speak: v.speak,
        voice: v.voice,
        enroll_step: v.enroll_step,
        enroll_total: v.enroll_total,
        enroll_line: v.enroll_line.clone(),
        enroll_error: v.enroll_error.clone(),
        ear: v.ear,
        mic_speaking: v.mic_speaking,
        mic_level: v.mic_level,
        heard: v.heard.clone(),
        heard_id: v.heard_id,
        speak_level: v.speak_level,
        activity: v.activity.clone(),
        reply: v.reply.clone(),
        log: v.log.clone(),
        lan_peers: v.lan_peers.clone(),
        signed_out: v.signed_out,
    }
}

pub(super) fn with_view(f: impl FnOnce(&mut PhoneView)) {
    if let Ok(mut g) = VIEW.lock() {
        f(g.get_or_insert_with(|| PhoneView {
            ai_missing: vec![],
            listen: "idle".into(),
            wake: String::new(),
            providers: String::new(),
            has_tts: false,
            speak: true,
            voice: -1.0,
            enroll_step: 0,
            enroll_total: ENROLL_TAKES as u32,
            enroll_line: String::new(),
            enroll_error: String::new(),
            ear: false,
            mic_speaking: false,
            mic_level: 0.0,
            heard: String::new(),
            heard_id: 0,
            speak_level: 0.0,
            activity: String::new(),
            reply: String::new(),
            log: vec![],
            lan_peers: vec![],
            signed_out: false,
        }));
    }
}

/// A line for the UI's log (kept to the last 200), like the desktop's.
pub(super) fn log(s: impl Into<String>) {
    let s = s.into();
    let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs());
    let line = format!("{:02}:{:02}:{:02}  {s}", (t / 3600 + 7) % 24, t / 60 % 60, t % 60); // shortcut: WIB clock for the log only
    logcat(&s);
    with_view(|v| {
        v.log.push(line);
        if v.log.len() > 200 {
            v.log.remove(0);
        }
    });
}

#[link(name = "log")]
unsafe extern "C" {
    fn __android_log_write(prio: i32, tag: *const std::ffi::c_char, text: *const std::ffi::c_char) -> i32;
}

/// The same line in logcat (tag `sora`), so a USB-connected computer can follow it: `adb logcat -s sora`.
pub(super) fn logcat(s: &str) {
    if let Ok(t) = std::ffi::CString::new(s.replace('\0', "")) {
        // SAFETY: both are NUL-terminated C strings that outlive the call; 4 = ANDROID_LOG_INFO.
        unsafe { __android_log_write(4, c"sora".as_ptr(), t.as_ptr()) };
    }
}


pub(super) fn set_heard(t: &str, seq: &AtomicU32) {
    let id = seq.fetch_add(1, Ordering::SeqCst) + 1;
    with_view(|v| (v.heard, v.heard_id) = (t.to_string(), id));
}

