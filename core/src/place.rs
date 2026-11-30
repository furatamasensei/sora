//! Where the user is, asked for only when something needs it: one fix reused while fresh, and the town of that fix
//! (OpenStreetMap reverse geocoding). Nothing here starts a location request by itself.
use crate::net::get_json;
use crate::Http;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// How long a fix serves nearby searches before a new one is taken.
pub const FRESH: Duration = Duration::from_secs(600);

/// The last fix: (lat, lon, when taken).
#[derive(Default)]
pub struct Place {
    fix: Mutex<Option<(f64, f64, Instant)>>,
}

impl Place {
    pub const fn new() -> Self {
        Self { fix: Mutex::new(None) }
    }

    /// A fix that arrived from elsewhere (the phone pushing one to the glasses).
    pub fn put(&self, lat: f64, lon: f64) {
        self.put_at(lat, lon, Instant::now());
    }

    fn put_at(&self, lat: f64, lon: f64, at: Instant) {
        *self.fix.lock().unwrap_or_else(|e| e.into_inner()) = Some((lat, lon, at));
    }

    /// The last fix of any age; never asks for a new one (the system prompt reads this).
    pub fn cached(&self) -> Option<(f64, f64)> {
        self.fix.lock().unwrap_or_else(|e| e.into_inner()).map(|(a, b, _)| (a, b))
    }

    /// A fix fresh enough for a nearby search: the cached one while under [`FRESH`], else `fetch` (stored when it
    /// gives one). None when there is no fresh fix and `fetch` fails.
    pub fn fresh(&self, fetch: impl FnOnce() -> Option<(f64, f64)>) -> Option<(f64, f64)> {
        if let Some((a, b, at)) = *self.fix.lock().unwrap_or_else(|e| e.into_inner()) {
            if at.elapsed() < FRESH {
                return Some((a, b));
            }
        }
        let (a, b) = fetch()?;
        self.put(a, b);
        Some((a, b))
    }
}

/// "lat,lon" (the phone tool `lokasi_sekarang`) as a fix.
pub fn parse_fix(s: &str) -> Option<(f64, f64)> {
    let (a, b) = s.trim().split_once(',')?;
    let (lat, lon) = (a.trim().parse::<f64>().ok()?, b.trim().parse::<f64>().ok()?);
    ((-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon)).then_some((lat, lon))
}

/// Town names by ~1 km cell, so one fix costs one lookup.
#[derive(Default)]
pub struct Towns {
    last: Mutex<Option<((i64, i64), Option<String>)>>,
}

impl Towns {
    /// The town at (lat, lon): cached for the same ~1 km cell (a failed lookup too, until the cell changes).
    pub fn name(&self, http: &dyn Http, lat: f64, lon: f64) -> Option<String> {
        let cell = ((lat * 100.0).round() as i64, (lon * 100.0).round() as i64);
        let mut last = self.last.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((c, name)) = last.as_ref() {
            if *c == cell {
                return name.clone();
            }
        }
        let (la, lo) = (format!("{lat:.5}"), format!("{lon:.5}"));
        let q = [("lat", la.as_str()), ("lon", lo.as_str()), ("format", "jsonv2"), ("zoom", "10"), ("accept-language", "id")];
        let name = get_json(http, "https://nominatim.openstreetmap.org/reverse", &q).ok().and_then(|v| {
            let a = &v["address"];
            ["city", "town", "municipality", "county", "state"].iter().find_map(|k| a[*k].as_str().map(str::to_string))
        });
        *last = Some((cell, name.clone()));
        name
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    #[test]
    fn a_fresh_fix_is_reused_and_a_stale_one_refetched() {
        let p = Place::new();
        let calls = AtomicU32::new(0);
        let fetch = || {
            calls.fetch_add(1, Ordering::Relaxed);
            Some((-6.9, 107.6))
        };
        assert_eq!(p.fresh(fetch), Some((-6.9, 107.6)));
        assert_eq!(p.fresh(|| panic!("fresh fix must be reused")), Some((-6.9, 107.6)));
        p.put_at(1.0, 2.0, Instant::now().checked_sub(FRESH + Duration::from_secs(1)).unwrap());
        assert_eq!(p.fresh(fetch), Some((-6.9, 107.6)), "stale: fetched again");
        assert_eq!(calls.load(Ordering::Relaxed), 2);
    }

    #[test]
    fn cached_never_fetches_and_a_failed_fetch_keeps_the_old_fix_for_the_prompt() {
        let p = Place::new();
        assert_eq!(p.cached(), None);
        p.put_at(1.0, 2.0, Instant::now().checked_sub(FRESH * 2).unwrap());
        assert_eq!(p.fresh(|| None), None, "no fresh fix for a search");
        assert_eq!(p.cached(), Some((1.0, 2.0)), "the prompt still has the old one");
    }

    #[test]
    fn fixes_parse_only_in_range() {
        assert_eq!(parse_fix("-6.914744,107.609810"), Some((-6.914744, 107.60981)));
        assert_eq!(parse_fix(" 1.5 , 2 "), Some((1.5, 2.0)));
        assert_eq!(parse_fix("izin lokasi belum diberikan"), None);
        assert_eq!(parse_fix("91,0"), None);
    }

    struct Geo(AtomicU32);
    impl Http for Geo {
        fn send(&self, _: &str, url: &str, _: &[(&str, &str)], _: &[u8]) -> Result<(u16, Vec<u8>), String> {
            self.0.fetch_add(1, Ordering::Relaxed);
            assert!(url.starts_with("https://nominatim.openstreetmap.org/reverse?"));
            Ok((200, br#"{"address":{"city":"Bandung","state":"Jawa Barat"}}"#.to_vec()))
        }
        fn stream_lines(&self, _: &str, _: &[(&str, &str)], _: &[u8], _: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
            unreachable!()
        }
    }

    #[test]
    fn the_town_is_looked_up_once_per_cell() {
        let (t, http) = (Towns::default(), Geo(AtomicU32::new(0)));
        assert_eq!(t.name(&http, -6.9147, 107.6098).as_deref(), Some("Bandung"));
        assert_eq!(t.name(&http, -6.9149, 107.6101).as_deref(), Some("Bandung"), "same cell");
        assert_eq!(http.0.load(Ordering::Relaxed), 1);
        t.name(&http, -7.6, 111.9);
        assert_eq!(http.0.load(Ordering::Relaxed), 2, "a new cell looks up again");
    }
}
