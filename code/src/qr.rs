//! A terminal QR for the sign-in code. One fixed symbol shape is enough: the payload is
//! "sorarin-login:" plus a 43-character code, so version 4, error correction L, byte mode, mask 0.
//! Shape: 33x33 modules, 80 data codewords + 20 error correction codewords in one block.

const SIZE: usize = 33;
const DATA_CODEWORDS: usize = 80;
const EC_CODEWORDS: usize = 20;
const MAX_BYTES: usize = 78;

/// The modules, dark = true; None when the payload does not fit this symbol.
pub fn encode(payload: &str) -> Option<Vec<Vec<bool>>> {
    let bytes = payload.as_bytes();
    if bytes.len() > MAX_BYTES {
        return None;
    }
    let mut bits = Vec::with_capacity(DATA_CODEWORDS * 8);
    push(&mut bits, 0b0100, 4);
    push(&mut bits, bytes.len() as u32, 8);
    for &b in bytes {
        push(&mut bits, b as u32, 8);
    }
    let capacity = DATA_CODEWORDS * 8;
    bits.resize(bits.len() + (capacity - bits.len()).min(4), false);
    while bits.len() % 8 != 0 {
        bits.push(false);
    }
    for pad in [0xECu32, 0x11].iter().cycle() {
        if bits.len() >= capacity {
            break;
        }
        push(&mut bits, *pad, 8);
    }
    let data: Vec<u8> = bits
        .chunks(8)
        .map(|c| c.iter().fold(0u8, |v, &b| (v << 1) | b as u8))
        .collect();
    let ec = reed_solomon(&data, EC_CODEWORDS);
    let mut codewords = data;
    codewords.extend(ec);

    let mut canvas = Canvas::new();
    canvas.draw_function_patterns();
    // version 4 leaves exactly 100 codewords (800 bits) plus 7 remainder bits for data
    let free = canvas.function.iter().flatten().filter(|&&f| !f).count();
    assert_eq!(
        free,
        DATA_CODEWORDS * 8 + EC_CODEWORDS * 8 + 7,
        "function pattern map is wrong"
    );
    canvas.draw_data(&codewords);
    canvas.mask();
    Some(canvas.modules)
}

/// Two characters per module (dark/light), four modules of quiet zone around the symbol.
pub fn render(modules: &[Vec<bool>]) -> String {
    let width = modules.len() + 8;
    let blank = " ".repeat(width * 2);
    let mut out = String::new();
    for _ in 0..4 {
        out.push_str(&blank);
        out.push('\n');
    }
    for row in modules {
        out.push_str("        ");
        for &dark in row {
            out.push_str(if dark { "██" } else { "  " });
        }
        out.push_str("        \n");
    }
    for _ in 0..4 {
        out.push_str(&blank);
        out.push('\n');
    }
    out
}

fn push(bits: &mut Vec<bool>, value: u32, len: usize) {
    for i in (0..len).rev() {
        bits.push((value >> i) & 1 == 1);
    }
}

fn bit(value: u32, i: usize) -> bool {
    (value >> i) & 1 == 1
}

struct Canvas {
    modules: Vec<Vec<bool>>,
    function: Vec<Vec<bool>>,
}

impl Canvas {
    fn new() -> Self {
        Self {
            modules: vec![vec![false; SIZE]; SIZE],
            function: vec![vec![false; SIZE]; SIZE],
        }
    }

    /// A module that belongs to a pattern, not to the data.
    fn set(&mut self, row: usize, col: usize, dark: bool) {
        self.modules[row][col] = dark;
        self.function[row][col] = true;
    }

    fn draw_function_patterns(&mut self) {
        for (row, col) in [(0, 0), (0, SIZE - 7), (SIZE - 7, 0)] {
            for dr in 0..7 {
                for dc in 0..7 {
                    let dark = dr == 0
                        || dr == 6
                        || dc == 0
                        || dc == 6
                        || ((2..=4).contains(&dr) && (2..=4).contains(&dc));
                    self.set(row + dr, col + dc, dark);
                }
            }
        }
        // separators (light) beside each finder
        for i in 0..8 {
            self.set(7, i, false);
            self.set(i, 7, false);
            self.set(7, SIZE - 1 - i, false);
            self.set(i, SIZE - 8, false);
            self.set(SIZE - 8, i, false);
            self.set(SIZE - 1 - i, 7, false);
        }
        // timing
        for i in 8..SIZE - 8 {
            self.set(6, i, i % 2 == 0);
            self.set(i, 6, i % 2 == 0);
        }
        // the one alignment pattern of version 4, centred at (26, 26)
        for dr in 0..5 {
            for dc in 0..5 {
                let dark = dr == 0 || dr == 4 || dc == 0 || dc == 4 || (dr == 2 && dc == 2);
                self.set(24 + dr, 24 + dc, dark);
            }
        }
        // the format areas, filled with their final bits (mask 0); only function modules are marked here
        self.draw_format();
    }

    fn draw_data(&mut self, codewords: &[u8]) {
        let mut i = 0;
        let total = codewords.len() * 8;
        let mut right = SIZE - 1;
        while right >= 1 {
            if right == 6 {
                right = 5;
            }
            for vert in 0..SIZE {
                for j in 0..2 {
                    let col = right - j;
                    let upward = (right + 1) & 2 == 0;
                    let row = if upward { SIZE - 1 - vert } else { vert };
                    if !self.function[row][col] && i < total {
                        self.modules[row][col] = bit(codewords[i / 8] as u32, 7 - (i % 8));
                        i += 1;
                    }
                }
            }
            if right < 2 {
                break;
            }
            right -= 2;
        }
    }

    fn mask(&mut self) {
        for row in 0..SIZE {
            for col in 0..SIZE {
                if !self.function[row][col] && (row + col) % 2 == 0 {
                    self.modules[row][col] = !self.modules[row][col];
                }
            }
        }
    }

    fn draw_format(&mut self) {
        let bits = format_bits(0b01, 0);
        for i in 0..=5 {
            self.set(i, 8, bit(bits, i));
        }
        self.set(7, 8, bit(bits, 6));
        self.set(8, 8, bit(bits, 7));
        self.set(8, 7, bit(bits, 8));
        for i in 9..15 {
            self.set(8, 14 - i, bit(bits, i));
        }
        for i in 0..8 {
            self.set(8, SIZE - 1 - i, bit(bits, i));
        }
        for i in 8..15 {
            self.set(SIZE - 15 + i, 8, bit(bits, i));
        }
        self.set(SIZE - 8, 8, true);
    }
}

/// The 15 format bits: error correction level and mask, BCH(15,5) protected, XOR 0x5412.
fn format_bits(level: u32, mask: u32) -> u32 {
    let data = (level << 3) | mask;
    let mut rem = data;
    for _ in 0..10 {
        rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    ((data << 10) | rem) ^ 0x5412
}

fn reed_solomon(data: &[u8], ec_len: usize) -> Vec<u8> {
    let mut poly = vec![1u8];
    for i in 0..ec_len {
        let mut next = vec![0u8; poly.len() + 1];
        let root = gf_pow(i as u8);
        for (j, &c) in poly.iter().enumerate() {
            next[j] ^= c;
            next[j + 1] ^= gf_mul(c, root);
        }
        poly = next;
    }
    let mut rem = vec![0u8; ec_len];
    for &byte in data {
        let factor = byte ^ rem[0];
        rem.remove(0);
        rem.push(0);
        for i in 0..ec_len {
            rem[i] ^= gf_mul(poly[i + 1], factor);
        }
    }
    rem
}

fn gf_mul(mut a: u8, mut b: u8) -> u8 {
    let mut product = 0u8;
    for _ in 0..8 {
        if b & 1 != 0 {
            product ^= a;
        }
        let high = a & 0x80;
        a <<= 1;
        if high != 0 {
            a ^= 0x1D;
        }
        b >>= 1;
    }
    product
}

fn gf_pow(power: u8) -> u8 {
    let mut v = 1u8;
    for _ in 0..power {
        v = gf_mul(v, 2);
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sign_in_code() -> String {
        format!(
            "{}abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG",
            crate::login::QR_PREFIX
        )
    }

    #[test]
    fn the_sign_in_payload_fits_and_has_the_right_shape() {
        let m = encode(&sign_in_code()).expect("57 bytes fit version 4-L");
        assert_eq!(m.len(), SIZE);
        assert!(m.iter().all(|r| r.len() == SIZE));
        // finder corners: 7x7 with a dark border and a dark 3x3 centre
        for (row, col) in [(0, 0), (0, SIZE - 7), (SIZE - 7, 0)] {
            assert!(m[row][col] && m[row + 6][col + 6] && m[row + 3][col + 3]);
            assert!(!m[row + 1][col + 1]);
        }
        // timing alternates
        assert!(m[6][8] && !m[6][9]);
        // the format bits beside the top-left finder read back as L / mask 0
        let mut bits = 0u32;
        for i in 0..=5 {
            bits |= (m[i][8] as u32) << i;
        }
        bits |= (m[7][8] as u32) << 6;
        bits |= (m[8][8] as u32) << 7;
        bits |= (m[8][7] as u32) << 8;
        for i in 9..15 {
            bits |= (m[8][14 - i] as u32) << i;
        }
        assert_eq!(bits, 0x77C4);
    }

    #[test]
    fn too_long_a_payload_is_refused_and_the_render_has_a_quiet_zone() {
        assert!(encode(&"x".repeat(MAX_BYTES + 1)).is_none());
        let text = render(&encode(&sign_in_code()).unwrap());
        let lines: Vec<&str> = text.lines().collect();
        assert!(lines[0].trim().is_empty());
        assert_eq!(lines.len(), SIZE + 8);
    }
}
