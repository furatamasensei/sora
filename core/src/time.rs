//! Calendar time without libc, so the glasses (SNTP clock + configured offset) and PCs format alike.
const DAYS: [&str; 7] = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
const MONTHS: [&str; 12] =
    ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];

/// Broken-down local time.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Tm {
    pub year: i64,
    pub month: u32,
    pub day: u32,
    pub hour: u32,
    pub min: u32,
    pub sec: u32,
    /// 0 = Sunday.
    pub wday: u32,
}

pub fn local(unix: i64, offset: i32) -> Tm {
    let t = unix + offset as i64;
    let (days, secs) = (t.div_euclid(86_400), t.rem_euclid(86_400));
    // Howard Hinnant's civil_from_days.
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let month = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    let year = yoe + era * 400 + i64::from(month <= 2);
    Tm {
        year,
        month,
        day,
        hour: (secs / 3600) as u32,
        min: (secs / 60 % 60) as u32,
        sec: (secs % 60) as u32,
        wday: (days + 4).rem_euclid(7) as u32,
    }
}

/// `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM[:SS]` read as a wall-clock time: (seconds as if it were UTC, date alone?).
/// Format it back with offset 0. None for anything else.
pub fn parse_local(s: &str) -> Option<(i64, bool)> {
    let (date, time) = match s.split_once('T') {
        Some((d, t)) => (d, Some(t)),
        None => (s, None),
    };
    let mut d = date.split('-').map(|p| p.parse::<i64>().ok());
    let (y, m, day) = (d.next()??, d.next()??, d.next()??);
    if d.next().is_some() || !(1..=12).contains(&m) || !(1..=31).contains(&day) {
        return None;
    }
    let secs = match time {
        None => 0,
        Some(t) => {
            let p: Vec<i64> = t.split(':').map(|x| x.parse().ok()).collect::<Option<_>>()?;
            match p[..] {
                [h, mi] | [h, mi, _] if h < 24 && mi < 60 => h * 3600 + mi * 60 + p.get(2).copied().unwrap_or(0),
                _ => return None,
            }
        }
    };
    // Howard Hinnant's days_from_civil.
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some(((era * 146_097 + doe - 719_468) * 86_400 + secs, time.is_none()))
}

/// strftime subset: %A day name, %B month name (Indonesian), %d %m %Y %H %M %S, %Z zone, %% percent.
pub fn format(unix: i64, offset: i32, zone: &str, fmt: &str) -> String {
    let t = local(unix, offset);
    let mut out = String::new();
    let mut chars = fmt.chars();
    while let Some(c) = chars.next() {
        if c != '%' {
            out.push(c);
            continue;
        }
        match chars.next() {
            Some('A') => out += DAYS[t.wday as usize],
            Some('B') => out += MONTHS[t.month as usize - 1],
            Some('d') => out += &format!("{:02}", t.day),
            Some('m') => out += &format!("{:02}", t.month),
            Some('Y') => out += &t.year.to_string(),
            Some('H') => out += &format!("{:02}", t.hour),
            Some('M') => out += &format!("{:02}", t.min),
            Some('S') => out += &format!("{:02}", t.sec),
            Some('Z') => out += zone,
            Some('%') => out.push('%'),
            Some(o) => {
                out.push('%');
                out.push(o);
            }
            None => out.push('%'),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_local_round_trips() {
        for t in ["2026-11-21T15:30", "2000-02-29T00:00", "1999-12-31T23:59", "2026-03-01T08:05"] {
            let (u, day) = parse_local(t).unwrap();
            assert!(!day);
            assert_eq!(format(u, 0, "", "%Y-%m-%dT%H:%M"), t);
        }
        assert_eq!(parse_local("2026-11-21"), Some((parse_local("2026-11-21T00:00").unwrap().0, true)));
        assert_eq!(parse_local("2026-11-21T15:30:10").unwrap().0 - parse_local("2026-11-21T15:30").unwrap().0, 10);
        for bad in ["besok", "2026-13-01", "2026-11-21T25:00", "2026-11-21T10", "2026-11-21-1"] {
            assert!(parse_local(bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn known_dates() {
        // 2026-11-17 03:15:22 WIB (UTC+7) = 2026-11-16 20:15:22 UTC.
        let unix = 1_794_860_122;
        assert_eq!(format(unix, 7 * 3600, "WIB", "%A, %d %B %Y, pukul %H.%M %Z"), "Selasa, 17 November 2026, pukul 03.15 WIB");
        assert_eq!(format(unix, 7 * 3600, "WIB", "IMG_%Y%m%d_%H%M%S.jpg"), "IMG_20261117_031522.jpg");
        assert_eq!(local(0, 0), Tm { year: 1970, month: 1, day: 1, hour: 0, min: 0, sec: 0, wday: 4 });
        assert_eq!(local(951_782_400, 0).month, 2); // 2000-02-29 (leap day)
        assert_eq!(local(951_782_400, 0).day, 29);
    }
}
