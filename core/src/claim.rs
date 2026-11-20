//! Several brains can hear the same "hey sora": the laptop (its mic and the glasses'), the glasses on
//! their own, the phone. Each claims an utterance on the LAN; the device nearest the user answers (the
//! glasses, then the phone, then the laptop), and clarity only decides between two of the same kind. A
//! brain waits for rival claims only when it has heard another brain lately.
use std::net::{IpAddr, Ipv4Addr, UdpSocket};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

pub const PORT: u16 = 47474;
/// How long an utterance waits for rival claims (they arrive within milliseconds on a LAN; the
/// devices' VADs close the same sentence up to ~200 ms apart).
pub const WINDOW: Duration = Duration::from_millis(300);
/// Claims whose speech ended this close to ours (wall clock, NTP-synced devices) are the same sentence.
/// Matched by when the speech ended, not when the claim arrived: the glasses' slow STT can delay their
/// claim by seconds.
const SAME_MS: i64 = 1000;
const HELLO_EVERY: Duration = Duration::from_secs(20);
const SWEEP_EVERY: Duration = Duration::from_secs(300);
const PEER_FOR: Duration = Duration::from_secs(60);

/// Speech loudness over that mic's own noise floor (a far mic hears the voice quieter, the room the same).
pub fn clarity(pcm: &[i16], noise: f32) -> f32 {
    let rms = (pcm.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / pcm.len().max(1) as f32).sqrt();
    rms / noise.max(1.0)
}

/// Unix ms when the speech ended (`tail_secs` of silence ago).
pub fn ended_ms(tail_secs: f32) -> i64 {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64);
    now - (tail_secs * 1000.0) as i64
}

/// Primary key: the glasses (mic at the mouth), then the phone, then the laptop. Loudness is not
/// comparable across devices (a desk mic's AGC always beats a phone in hand), so priority decides first.
fn rank(device: &str) -> u8 {
    match device {
        "kacamata" => 3,
        "hp" => 2,
        _ => 1,
    }
}

struct Claim {
    dev: String,
    score: f32,
    end: i64,
    got: Instant,
}

#[derive(Default)]
pub struct Claims {
    seen: Vec<Claim>,
    peer: Option<Instant>,
    /// Each brain heard from, and when last.
    devices: Vec<(String, Instant)>,
}

impl Claims {
    /// A datagram from the LAN (ours echo back too: ignored).
    pub fn heard(&mut self, msg: &str, me: &str, now: Instant) {
        let w: Vec<&str> = msg.split_whitespace().collect();
        match w.as_slice() {
            [_, dev, ..] if *dev == me => return,
            ["sora-claim", dev, score, end] => {
                let (Ok(score), Ok(end)) = (score.parse(), end.parse()) else { return };
                self.seen.push(Claim { dev: dev.to_string(), score, end, got: now });
            }
            ["sora-here", _] => {}
            _ => return,
        }
        self.peer = Some(now);
        match self.devices.iter_mut().find(|d| d.0 == w[1]) {
            Some(d) => d.1 = now,
            None => self.devices.push((w[1].to_string(), now)),
        }
        self.seen.retain(|c| now.duration_since(c.got) < Duration::from_secs(30));
    }

    /// Another brain was heard from lately, so claims are worth waiting for.
    pub fn has_peers(&self, now: Instant) -> bool {
        self.peer.is_some_and(|t| now.duration_since(t) < PEER_FOR)
    }

    /// Brains heard from lately ("laptop", "kacamata", "hp"), for the UI's device icons.
    pub fn devices(&self, now: Instant) -> Vec<String> {
        self.devices.iter().filter(|d| now.duration_since(d.1) < PEER_FOR).map(|d| d.0.clone()).collect()
    }

    fn same(&self, end: i64) -> impl Iterator<Item = &Claim> {
        self.seen.iter().filter(move |c| (c.end - end).abs() < SAME_MS)
    }

    fn rivals(&self, end: i64) -> String {
        let mut best: Vec<(&str, f32)> = vec![];
        for c in self.same(end) {
            match best.iter_mut().find(|b| b.0 == c.dev) {
                Some(b) => b.1 = b.1.max(c.score),
                None => best.push((&c.dev, c.score)),
            }
        }
        best.iter().map(|(d, s)| format!("{d} {s:.1}")).collect::<Vec<_>>().join(", ")
    }

    /// The sentence that ended at `end`, which we claimed at `claimed`, is someone else's to answer: their
    /// device is nearer the user ([`rank`]), or the same kind and they heard it more clearly (equal clarity:
    /// by device name, so exactly one of two equal-rank equal-score devices answers), or they claimed it more
    /// than [`WINDOW`] before us, so they have already gone ahead without seeing our claim.
    pub fn beaten(&self, me: &str, score: f32, end: i64, claimed: Instant) -> bool {
        let mine = rank(me);
        self.same(end).any(|c| {
            let theirs = rank(&c.dev);
            theirs > mine || (theirs == mine && (c.score > score || (c.score == score && c.dev.as_str() > me))) || c.got + WINDOW < claimed
        })
    }
}

/// The LAN side: broadcast our claims, collect the others'.
pub struct Lan {
    sock: Arc<UdpSocket>,
    me: &'static str,
    pub claims: Arc<Mutex<Claims>>,
    hello: Mutex<Option<Instant>>,
    sweep: Mutex<Option<Instant>>,
    /// Datagrams received (ours included): shows in the log whether the LAN reaches us at all.
    got: Arc<AtomicU32>,
    /// Brains heard from, by address: also sent to directly, since some routers don't pass broadcasts
    /// between two WiFi clients (seen: laptop and phone never got each other's, the glasses got both).
    peers: Arc<Mutex<Vec<IpAddr>>>,
}

/// Our LAN address (the route a public address would take; nothing is sent).
fn own_ip() -> Option<Ipv4Addr> {
    let s = UdpSocket::bind(("0.0.0.0", 0)).ok()?;
    s.connect(("1.1.1.1", 53)).ok()?;
    match s.local_addr().ok()?.ip() {
        IpAddr::V4(ip) if !ip.is_unspecified() => Some(ip),
        _ => None,
    }
}

impl Lan {
    pub fn start(me: &'static str) -> Result<Self, String> {
        let sock = UdpSocket::bind(("0.0.0.0", PORT)).map_err(|e| format!("klaim LAN: {e}"))?;
        sock.set_broadcast(true).map_err(|e| e.to_string())?;
        // Shared, not `try_clone`d: lwIP on the glasses has no dup() ("Function not implemented").
        let sock = Arc::new(sock);
        let rx = sock.clone();
        let claims = Arc::new(Mutex::new(Claims::default()));
        let c = claims.clone();
        let got = Arc::new(AtomicU32::new(0));
        let g2 = got.clone();
        let peers = Arc::new(Mutex::new(Vec::<IpAddr>::new()));
        let p2 = peers.clone();
        std::thread::Builder::new()
            .stack_size(4096)
            .spawn(move || {
                let mut buf = [0u8; 128];
                while let Ok((n, from)) = rx.recv_from(&mut buf) {
                    g2.fetch_add(1, Ordering::Relaxed);
                    let ip = from.ip();
                    if own_ip().is_none_or(|o| IpAddr::V4(o) != ip) && buf[..n].starts_with(b"sora-") {
                        if let Ok(mut p) = p2.lock() {
                            if !p.contains(&ip) {
                                p.push(ip);
                            }
                        }
                    }
                    if let (Ok(s), Ok(mut g)) = (std::str::from_utf8(&buf[..n]), c.lock()) {
                        g.heard(s, me, Instant::now());
                    }
                }
            })
            .map_err(|e| e.to_string())?;
        Ok(Self { sock, me, claims, hello: Mutex::new(None), sweep: Mutex::new(None), got, peers })
    }

    fn say(&self, msg: &str) {
        let _ = self.sock.send_to(msg.as_bytes(), ("255.255.255.255", PORT));
        for ip in self.peers.lock().map(|p| p.clone()).unwrap_or_default() {
            let _ = self.sock.send_to(msg.as_bytes(), (ip, PORT));
        }
    }

    /// Call while listening: lets the others know a brain is here (so they wait for claims).
    pub fn tick(&self) {
        let Ok(mut h) = self.hello.lock() else { return };
        if h.is_none_or(|t| t.elapsed() >= HELLO_EVERY) {
            *h = Some(Instant::now());
            let msg = format!("sora-here {}", self.me);
            self.say(&msg);
            // Find brains the broadcast doesn't reach: knock on every address of our /24 directly (each one
            // costs an ARP query, so only every few minutes).
            // shortcut: assumes a /24 home LAN; read the real netmask if larger LANs matter.
            let Ok(mut sw) = self.sweep.lock() else { return };
            if sw.is_some_and(|t| t.elapsed() < SWEEP_EVERY) {
                return;
            }
            *sw = Some(Instant::now());
            if let Some(o) = own_ip() {
                let [a, b, c, me] = o.octets();
                for d in (1..=254u8).filter(|&d| d != me) {
                    let _ = self.sock.send_to(msg.as_bytes(), (Ipv4Addr::new(a, b, c, d), PORT));
                }
            }
        }
    }

    /// Announces the sentence that ended at `end` ([`ended_ms`]); returns whether to wait [`WINDOW`] for rivals.
    pub fn claim(&self, score: f32, end: i64) -> bool {
        self.say(&format!("sora-claim {} {score:.3} {end}", self.me));
        self.claims.lock().is_ok_and(|c| c.has_peers(Instant::now()))
    }

    pub fn devices(&self) -> Vec<String> {
        self.claims.lock().map(|c| c.devices(Instant::now())).unwrap_or_default()
    }

    pub fn beaten(&self, score: f32, end: i64, claimed: Instant) -> bool {
        self.claims.lock().is_ok_and(|c| c.beaten(self.me, score, end, claimed))
    }

    /// Log line for the decision on the sentence that ended at `end`.
    pub fn verdict(&self, score: f32, end: i64) -> String {
        let rivals = self.claims.lock().map(|c| c.rivals(end)).unwrap_or_default();
        format!("🤝 klaim: {} {score:.1} vs [{rivals}] ({} paket LAN)", self.me, self.got.load(Ordering::Relaxed))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const END: i64 = 1_800_000_000_000;

    #[test]
    fn clearer_rival_wins_same_sentence_only() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim pc 5.000 {}", END + 200), "laptop", t);
        assert!(c.beaten("laptop", 3.0, END, t));
        assert!(!c.beaten("laptop", 6.0, END, t));
        assert!(!c.beaten("laptop", 3.0, END + 2000, t)); // a later sentence
    }

    #[test]
    fn closer_device_wins_even_when_less_clear() {
        // The phone in hand hears it quieter than the laptop's AGC'd desk mic, and still answers.
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim hp 1.000 {END}"), "laptop", t);
        assert!(c.beaten("laptop", 9.0, END, t));
    }

    #[test]
    fn glasses_beat_everyone_regardless_of_clarity() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim hp 8.000 {END}"), "kacamata", t);
        c.heard(&format!("sora-claim laptop 9.000 {END}"), "kacamata", t);
        assert!(!c.beaten("kacamata", 1.0, END, t));
    }

    #[test]
    fn same_kind_still_uses_clarity() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim pc 9.000 {END}"), "laptop", t);
        assert!(c.beaten("laptop", 3.0, END, t));
        let mut d = Claims::default();
        d.heard(&format!("sora-claim pc 1.000 {END}"), "laptop", t);
        assert!(!d.beaten("laptop", 3.0, END, t));
    }

    #[test]
    fn equal_rank_and_score_goes_by_name_once() {
        // Two rank-1 devices at the same 3-decimal score: the name decides, so exactly one answers.
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim pc 5.123 {END}"), "lp", t);
        assert!(c.beaten("lp", 5.123, END, t));
        let mut d = Claims::default();
        d.heard(&format!("sora-claim lp 5.123 {END}"), "pc", t);
        assert!(!d.beaten("pc", 5.123, END, t));
    }

    #[test]
    fn late_claimant_yields_to_whoever_went_ahead() {
        // The laptop claimed 1.5 s before the slow glasses: it already answered, even if less clearly.
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim laptop 2.000 {END}"), "kacamata", t);
        assert!(c.beaten("kacamata", 5.0, END - 300, t + Duration::from_millis(1500)));
        assert!(!c.beaten("kacamata", 5.0, END - 300, t + Duration::from_millis(100)));
    }

    #[test]
    fn tie_goes_by_rank() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim kacamata 4.000 {END}"), "laptop", t);
        assert!(c.beaten("laptop", 4.0, END, t));
        let mut g = Claims::default();
        g.heard(&format!("sora-claim laptop 4.000 {END}"), "kacamata", t);
        assert!(!g.beaten("kacamata", 4.0, END, t));
    }

    #[test]
    fn own_echo_and_junk_ignored() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard(&format!("sora-claim hp 9.000 {END}"), "hp", t);
        c.heard("hello world", "hp", t);
        c.heard("sora-claim laptop notanumber 5", "hp", t);
        assert!(!c.has_peers(t));
        assert!(!c.beaten("hp", 1.0, END, t));
    }

    #[test]
    fn hello_makes_a_peer_for_a_minute() {
        let (mut c, t) = (Claims::default(), Instant::now());
        c.heard("sora-here kacamata", "laptop", t);
        assert_eq!(c.devices(t), vec!["kacamata".to_string()]);
        assert!(c.has_peers(t + Duration::from_secs(59)));
        assert!(!c.has_peers(t + Duration::from_secs(61)));
    }

    #[test]
    fn clarity_is_loudness_over_floor() {
        assert!((clarity(&[1000, -1000], 500.0) - 2.0).abs() < 1e-3);
    }
}
