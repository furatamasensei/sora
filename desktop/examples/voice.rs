//! Pairwise voiceprint similarity of WAVs (16 kHz mono i16): `cargo run --release --example voice -- a.wav b.wav …`
//! `--parts a.wav …`: per-1.5 s scores against the enrolled owner voiceprint (what the assistant checks).
#[path = "../src/speaker.rs"]
#[allow(dead_code)]
mod speaker;

fn main() {
    let mut s = speaker::Speaker::load().unwrap();
    let mut files: Vec<String> = std::env::args().skip(1).collect();
    let read = |f: &str| {
        let w = std::fs::read(f).unwrap();
        let d = w.windows(4).position(|c| c == b"data").unwrap() + 8;
        w[d..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect::<Vec<i16>>()
    };
    if files.first().is_some_and(|f| f == "--parts") {
        files.remove(0);
        let vp = speaker::Voiceprint::load().expect("no voiceprint enrolled");
        for f in &files {
            let pcm = read(f);
            let (keep, scores) = s.owner_parts(&pcm, &vp);
            let sc: Vec<String> = scores.iter().map(|x| format!("{x:.2}")).collect();
            println!("{:>26} kept {:.1}/{:.1} s  [{}]", f.rsplit('/').next().unwrap(), keep.len() as f32 / 16000.0, pcm.len() as f32 / 16000.0, sc.join(" "));
        }
        return;
    }
    let embs: Vec<_> = files
        .iter()
        .map(|f| {
            let pcm = read(f);
            let t = std::time::Instant::now();
            let e = s.embed(&pcm).unwrap();
            eprintln!("{:>28} {:.1} s audio, {} ms", f.rsplit('/').next().unwrap(), pcm.len() as f32 / 16000.0, t.elapsed().as_millis());
            e
        })
        .collect();
    let name = |f: &str| f.rsplit('/').next().unwrap().chars().take(10).collect::<String>();
    print!("{:>10}", "");
    files.iter().for_each(|f| print!(" {:>10}", name(f)));
    println!();
    for (i, a) in embs.iter().enumerate() {
        print!("{:>10}", name(&files[i]));
        embs.iter().for_each(|b| print!(" {:>10.2}", speaker::cosine(a, b)));
        println!();
    }
}
