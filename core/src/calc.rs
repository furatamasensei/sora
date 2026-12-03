//! `hitung`: exact arithmetic for the model (specs/012 FR-019). Rationals over i128, so a number
//! Sora states that no cell or formula gave comes from a checked calculation, never from its own head.
use serde_json::{json, Value};

/// The tool's spec, offered on every device.
pub fn spec() -> Value {
    json!({"type": "function", "function": {
        "name": "hitung",
        "description": "Hitung aritmetika dengan tepat. Pakai titik untuk desimal (1.5), tanpa pemisah ribuan; koma memisahkan argumen fungsi. Operator: + - * / ( ) dan persen di belakang angka (10% = 0.1). Fungsi: sum(...), avg(...), min(...), max(...). Pakai tool ini untuk setiap angka yang tidak dibaca dari sel atau dihitung oleh lembar.",
        "parameters": {"type": "object", "properties": {"expr": {"type": "string", "description": "Ekspresi, mis. \"(25000-18000)*3\" atau \"sum(1, 2, 3.5)\"."}}, "required": ["expr"]}
    }})
}

/// `{"expr": "..."}` → the result as text, exact or marked `≈`.
pub fn run(args: &Value) -> Result<String, String> {
    let expr = args["expr"].as_str().unwrap_or("").trim();
    if expr.is_empty() {
        return Err("ekspresinya kosong; tulis angkanya, mis. \"(25000-18000)*3\"".into());
    }
    eval(expr).map(Q::text)
}

/// A fraction, always reduced and with a positive denominator.
#[derive(Clone, Copy)]
struct Q {
    n: i128,
    d: i128,
}

fn overflow() -> String {
    "angkanya terlalu besar untuk dihitung".into()
}

fn bad() -> String {
    "ekspresi tidak bisa dibaca; pakai angka, + - * / ( ), persen, atau sum/avg/min/max".into()
}

impl Q {
    fn new(n: i128, d: i128) -> Result<Q, String> {
        if d == 0 {
            return Err("pembagian dengan nol tidak bisa dihitung".into());
        }
        let (n, d) = if d < 0 { (n.checked_neg().ok_or_else(overflow)?, -d) } else { (n, d) };
        let g = gcd(n.unsigned_abs(), d as u128) as i128;
        Ok(Q { n: n / g, d: d / g })
    }

    fn zero() -> Q {
        Q { n: 0, d: 1 }
    }

    fn add(self, o: Q) -> Result<Q, String> {
        let n = self.n.checked_mul(o.d).and_then(|a| o.n.checked_mul(self.d).and_then(|b| a.checked_add(b))).ok_or_else(overflow)?;
        Q::new(n, self.d.checked_mul(o.d).ok_or_else(overflow)?)
    }

    fn sub(self, o: Q) -> Result<Q, String> {
        self.add(o.neg()?)
    }

    fn mul(self, o: Q) -> Result<Q, String> {
        Q::new(self.n.checked_mul(o.n).ok_or_else(overflow)?, self.d.checked_mul(o.d).ok_or_else(overflow)?)
    }

    fn div(self, o: Q) -> Result<Q, String> {
        if o.n == 0 {
            return Err("pembagian dengan nol tidak bisa dihitung".into());
        }
        Q::new(self.n.checked_mul(o.d).ok_or_else(overflow)?, self.d.checked_mul(o.n).ok_or_else(overflow)?)
    }

    fn neg(self) -> Result<Q, String> {
        Q::new(self.n.checked_neg().ok_or_else(overflow)?, self.d)
    }

    fn less(self, o: Q) -> bool {
        match (self.n.checked_mul(o.d), o.n.checked_mul(self.d)) {
            (Some(a), Some(b)) => a < b,
            _ => (self.n as f64 / self.d as f64) < (o.n as f64 / o.d as f64),
        }
    }

    /// Exact when the fraction terminates (denominator only 2s and 5s), else 10 places after `≈`.
    fn text(self) -> String {
        let (mut d, mut twos, mut fives) = (self.d, 0u32, 0u32);
        while d % 2 == 0 {
            d /= 2;
            twos += 1;
        }
        while d % 5 == 0 {
            d /= 5;
            fives += 1;
        }
        let places = twos.max(fives);
        if d == 1 {
            if let Some(scaled) = 10i128.checked_pow(places).and_then(|p| self.n.checked_mul(p)).map(|v| v / self.d) {
                return decimal(scaled, places);
            }
        }
        let scale = 10_000_000_000i128;
        match self.n.checked_mul(scale) {
            Some(n) => {
                let q = n / self.d;
                let r = n % self.d;
                let q = if r.unsigned_abs() * 2 >= self.d as u128 { q + n.signum() } else { q };
                format!("≈{}", decimal(q, 10))
            }
            None => format!("{}/{}", self.n, self.d),
        }
    }
}

fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a.max(1)
}

/// `scaled` over 10^`places`, with trailing zeros dropped.
fn decimal(scaled: i128, places: u32) -> String {
    let digits = scaled.unsigned_abs().to_string();
    let mut s = if places == 0 {
        digits
    } else {
        let digits = if digits.len() <= places as usize { format!("{}{digits}", "0".repeat(places as usize + 1 - digits.len())) } else { digits };
        let at = digits.len() - places as usize;
        format!("{}.{}", &digits[..at], &digits[at..])
    };
    if s.contains('.') {
        s = s.trim_end_matches('0').trim_end_matches('.').to_string();
    }
    if scaled < 0 { format!("-{s}") } else { s }
}

fn eval(s: &str) -> Result<Q, String> {
    let mut p = P { s: s.as_bytes(), i: 0 };
    let v = p.expr()?;
    p.ws();
    if p.i == p.s.len() { Ok(v) } else { Err(bad()) }
}

struct P<'a> {
    s: &'a [u8],
    i: usize,
}

impl<'a> P<'a> {
    fn peek(&self) -> Option<u8> {
        self.s.get(self.i).copied()
    }

    fn ws(&mut self) {
        while self.peek().is_some_and(|c| c.is_ascii_whitespace()) {
            self.i += 1;
        }
    }

    fn eat(&mut self, c: u8) -> bool {
        self.ws();
        if self.peek() == Some(c) {
            self.i += 1;
            true
        } else {
            false
        }
    }

    fn expr(&mut self) -> Result<Q, String> {
        let mut v = self.term()?;
        loop {
            if self.eat(b'+') {
                v = v.add(self.term()?)?;
            } else if self.eat(b'-') {
                v = v.sub(self.term()?)?;
            } else {
                return Ok(v);
            }
        }
    }

    fn term(&mut self) -> Result<Q, String> {
        let mut v = self.unary()?;
        loop {
            if self.eat(b'*') {
                v = v.mul(self.unary()?)?;
            } else if self.eat(b'/') {
                v = v.div(self.unary()?)?;
            } else {
                return Ok(v);
            }
        }
    }

    fn unary(&mut self) -> Result<Q, String> {
        if self.eat(b'-') {
            return self.unary()?.neg();
        }
        let mut v = self.primary()?;
        while self.eat(b'%') {
            v = v.div(Q::new(1, 100)?)?;
        }
        Ok(v)
    }

    fn primary(&mut self) -> Result<Q, String> {
        self.ws();
        if self.eat(b'(') {
            let v = self.expr()?;
            if !self.eat(b')') {
                return Err(bad());
            }
            return Ok(v);
        }
        match self.peek() {
            Some(c) if c.is_ascii_digit() || c == b'.' => self.number(),
            Some(c) if c.is_ascii_alphabetic() => {
                let start = self.i;
                while self.peek().is_some_and(|c| c.is_ascii_alphabetic()) {
                    self.i += 1;
                }
                let name = String::from_utf8_lossy(&self.s[start..self.i]).to_lowercase();
                if !self.eat(b'(') {
                    return Err(bad());
                }
                let mut args = vec![];
                if !self.eat(b')') {
                    loop {
                        args.push(self.expr()?);
                        if self.eat(b')') {
                            break;
                        }
                        if !self.eat(b',') {
                            return Err(bad());
                        }
                    }
                }
                func(&name, args)
            }
            _ => Err(bad()),
        }
    }

    /// `1.5`; a comma is never a decimal point (it separates arguments).
    fn number(&mut self) -> Result<Q, String> {
        let start = self.i;
        while self.peek().is_some_and(|c| c.is_ascii_digit() || c == b'.') {
            self.i += 1;
        }
        let t = String::from_utf8_lossy(&self.s[start..self.i]).to_string();
        let (int, frac) = t.split_once('.').unwrap_or((t.as_str(), ""));
        if int.is_empty() && frac.is_empty() {
            return Err(bad());
        }
        let digits = format!("{int}{frac}");
        let n: i128 = digits.parse().map_err(|_| overflow())?;
        let d = 10i128.checked_pow(frac.len() as u32).ok_or_else(overflow)?;
        Q::new(n, d)
    }
}

fn func(name: &str, args: Vec<Q>) -> Result<Q, String> {
    let empty = || format!("fungsi {name} butuh angka di dalam tanda kurung");
    match name {
        "sum" => args.into_iter().try_fold(Q::zero(), |a, b| a.add(b)),
        "avg" | "average" => {
            let n = args.len();
            if n == 0 {
                return Err(empty());
            }
            args.into_iter().try_fold(Q::zero(), |a, b| a.add(b))?.div(Q::new(n as i128, 1)?)
        }
        "min" | "max" => {
            let mut it = args.into_iter();
            let first = it.next().ok_or_else(empty)?;
            it.try_fold(first, |a, b| Ok::<Q, String>(if (name == "min") == b.less(a) { b } else { a }))
        }
        _ => Err(format!("fungsi {name} tidak dikenal; yang ada: sum, avg, min, max")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn calc(expr: &str) -> String {
        run(&json!({ "expr": expr })).unwrap()
    }

    #[test]
    fn exact_arithmetic_never_rounds_a_terminating_decimal() {
        assert_eq!(calc("0.1+0.2"), "0.3");
        assert_eq!(calc("10% * 250"), "25");
        assert_eq!(calc("sum(1,2,3.5)"), "6.5");
        assert_eq!(calc("avg(1,2,3)"), "2");
        assert_eq!(calc("(2+3)*(4-1)"), "15");
        assert_eq!(calc("-2*3"), "-6");
        assert_eq!(calc("1.5%"), "0.015");
        assert_eq!(calc("min(3,1,2)+max(3,1,2)"), "4");
        assert_eq!(calc("25000/4"), "6250");
    }

    #[test]
    fn a_repeating_decimal_is_marked_approximate() {
        assert_eq!(calc("1/3"), "≈0.3333333333");
        assert_eq!(calc("2/3"), "≈0.6666666667");
        assert_eq!(calc("1/3*3"), "1", "the fraction stays exact until it is printed");
    }

    #[test]
    fn impossible_input_is_refused_in_plain_words() {
        assert!(run(&json!({"expr": "1/0"})).unwrap_err().contains("nol"));
        assert!(run(&json!({"expr": "1,5+1"})).is_err(), "a comma separates arguments, never a decimal");
        assert!(run(&json!({"expr": "abc"})).is_err());
        assert!(run(&json!({"expr": "1+"})).is_err());
        assert!(run(&json!({"expr": ""})).is_err());
        assert!(run(&json!({"expr": "akar(4)"})).unwrap_err().contains("tidak dikenal"));
        let nines = "9".repeat(40);
        assert!(run(&json!({"expr": nines})).is_err(), "overflow is refused, not wrapped");
        assert!(run(&json!({"expr": "99999999999999999999999999999999999999*99999999999999999999999999999999999999"})).is_err());
    }
}