/*
 * A small QR encoder: byte mode, error correction level M, versions 1-6 (a 57-byte login code
 * needs version 4). No dependency; the whole standard it uses is below.
 *
 * MIT License. Copyright (c) 2026 Sorarin.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
 * associated documentation files (the "Software"), to deal in the Software without restriction,
 * including without limitation the rights to use, copy, modify, merge, publish, distribute,
 * sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or
 * substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
 * BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 * NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
 * DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

// version: [data codewords, error-correction codewords per block, blocks], level M
const ECC = {
  1: [16, 10, 1],
  2: [28, 16, 1],
  3: [44, 26, 1],
  4: [64, 18, 2],
  5: [86, 24, 2],
  6: [108, 16, 4],
};

// GF(256) with the QR polynomial; EXP doubled so a sum of two logs never needs a modulo.
const EXP = new Uint8Array(512);
const LOG = new Uint8Array(256);
for (let i = 0, x = 1; i < 255; i++) {
  EXP[i] = x;
  LOG[x] = i;
  x <<= 1;
  if (x & 0x100) x ^= 0x11d;
}
for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];

const mul = (a, b) => (a === 0 || b === 0 ? 0 : EXP[LOG[a] + LOG[b]]);

/** The generator polynomial for n error-correction codewords: the product of (x - a^i). */
function generator(n) {
  let g = [1];
  for (let i = 0; i < n; i++) {
    const next = new Array(g.length + 1).fill(0);
    for (let j = 0; j < g.length; j++) {
      next[j] ^= g[j];
      next[j + 1] ^= mul(g[j], EXP[i]);
    }
    g = next;
  }
  return g;
}

/** The n error-correction codewords of one block (division of the block by the generator). */
function ecc(data, n) {
  const g = generator(n);
  const rem = new Uint8Array(n);
  for (const byte of data) {
    const factor = byte ^ rem[0];
    rem.copyWithin(0, 1);
    rem[n - 1] = 0;
    if (factor) for (let i = 0; i < n; i++) rem[i] ^= mul(g[i + 1], factor);
  }
  return rem;
}

function codewords(bytes, version) {
  const [dataLen, eccLen, blocks] = ECC[version];
  const bits = [];
  const push = (value, count) => {
    for (let i = count - 1; i >= 0; i--) bits.push((value >>> i) & 1);
  };
  push(0b0100, 4); // byte mode
  push(bytes.length, 8); // versions 1-9 carry the length in 8 bits
  for (const b of bytes) push(b, 8);
  const capacity = dataLen * 8;
  for (let i = 0; i < 4 && bits.length < capacity; i++) bits.push(0); // terminator
  while (bits.length % 8) bits.push(0);
  const data = [];
  for (let i = 0; i < bits.length; i += 8) {
    let byte = 0;
    for (let j = 0; j < 8; j++) byte = (byte << 1) | bits[i + j];
    data.push(byte);
  }
  for (let pad = 0; data.length < dataLen; pad++) data.push(pad % 2 ? 0x11 : 0xec);

  const per = dataLen / blocks;
  const ds = [];
  const es = [];
  for (let b = 0; b < blocks; b++) {
    const block = data.slice(b * per, (b + 1) * per);
    ds.push(block);
    es.push(ecc(block, eccLen));
  }
  const out = [];
  for (let i = 0; i < per; i++) for (const block of ds) out.push(block[i]);
  for (let i = 0; i < eccLen; i++) for (const block of es) out.push(block[i]);
  return out;
}

function formatBits(mask) {
  const data = mask; // level M is 00 in the top two bits
  const gen = 0b10100110111; // x^10 + x^8 + x^5 + x^4 + x^2 + x + 1
  let rem = data << 10;
  for (let i = 14; i >= 10; i--) if ((rem >>> i) & 1) rem ^= gen << (i - 10);
  return ((data << 10) | rem) ^ 0b101010000010010;
}

function maskBit(mask, r, c) {
  switch (mask) {
    case 0: return (r + c) % 2 === 0;
    case 1: return r % 2 === 0;
    case 2: return c % 3 === 0;
    case 3: return (r + c) % 3 === 0;
    case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
    case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
    case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
    default: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
  }
}

/** Finders, separators, timing, alignment, the dark module and the format strips. */
function baseMatrix(version) {
  const size = version * 4 + 17;
  const m = Array.from({ length: size }, () => new Uint8Array(size));
  const fixed = Array.from({ length: size }, () => new Uint8Array(size));
  const put = (r, c, dark) => {
    if (r < 0 || c < 0 || r >= size || c >= size) return;
    m[r][c] = dark ? 1 : 0;
    fixed[r][c] = 1;
  };

  for (const [r0, c0] of [[0, 0], [0, size - 7], [size - 7, 0]]) {
    for (let r = -1; r <= 7; r++) {
      for (let c = -1; c <= 7; c++) {
        const inside = r >= 0 && r <= 6 && c >= 0 && c <= 6;
        const dark = inside && (r === 0 || r === 6 || c === 0 || c === 6 || (r >= 2 && r <= 4 && c >= 2 && c <= 4));
        put(r0 + r, c0 + c, dark);
      }
    }
  }

  for (let i = 8; i < size - 8; i++) {
    put(6, i, i % 2 === 0);
    put(i, 6, i % 2 === 0);
  }

  // versions 2-6 have their second alignment position at size - 7; the three corners where a
  // finder already sits are skipped, the rest may overwrite the timing rows as the standard asks
  if (version > 1) {
    const at = [6, size - 7];
    for (let i = 0; i < 2; i++) {
      for (let j = 0; j < 2; j++) {
        if ((i === 0 && j === 0) || (i === 0 && j === 1) || (i === 1 && j === 0)) continue;
        const r = at[i];
        const c = at[j];
        for (let dr = -2; dr <= 2; dr++) {
          for (let dc = -2; dc <= 2; dc++) {
            put(r + dr, c + dc, Math.max(Math.abs(dr), Math.abs(dc)) !== 1);
          }
        }
      }
    }
  }

  const reserved = [];
  for (let i = 0; i <= 5; i++) reserved.push([i, 8]);
  reserved.push([7, 8], [8, 8], [8, 7]);
  for (let i = 9; i < 15; i++) reserved.push([8, 14 - i]);
  for (let i = 0; i < 8; i++) reserved.push([8, size - 1 - i]);
  for (let i = 8; i < 15; i++) reserved.push([size - 15 + i, 8]);
  reserved.push([size - 8, 8]);
  for (const [r, c] of reserved) fixed[r][c] = 1;

  return { m, fixed, size };
}

function writeFormat(m, mask) {
  const size = m.length;
  const bits = formatBits(mask);
  const bit = (i) => (bits >>> i) & 1;
  for (let i = 0; i <= 5; i++) m[i][8] = bit(i);
  m[7][8] = bit(6);
  m[8][8] = bit(7);
  m[8][7] = bit(8);
  for (let i = 9; i < 15; i++) m[8][14 - i] = bit(i);
  for (let i = 0; i < 8; i++) m[8][size - 1 - i] = bit(i);
  for (let i = 8; i < 15; i++) m[size - 15 + i][8] = bit(i);
  m[size - 8][8] = 1; // the always-dark module
}

function placeData(m, fixed, data, mask) {
  const size = m.length;
  const total = data.length * 8;
  let i = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5; // skip the vertical timing column
    for (let vert = 0; vert < size; vert++) {
      for (let j = 0; j < 2; j++) {
        const col = right - j;
        const upward = ((right + 1) & 2) === 0;
        const row = upward ? size - 1 - vert : vert;
        if (fixed[row][col]) continue;
        let dark = 0;
        if (i < total) {
          dark = (data[i >> 3] >>> (7 - (i & 7))) & 1;
          i++;
        }
        m[row][col] = dark ^ (maskBit(mask, row, col) ? 1 : 0);
      }
    }
  }
}

/** How much a masking looks like something else: runs, blocks and the dark ratio. */
function penalty(m) {
  const size = m.length;
  let score = 0;
  const runs = (get) => {
    for (let a = 0; a < size; a++) {
      let run = 1;
      for (let b = 1; b <= size; b++) {
        if (b < size && get(a, b) === get(a, b - 1)) {
          run++;
          continue;
        }
        if (run >= 5) score += 3 + (run - 5);
        run = 1;
      }
    }
  };
  runs((r, c) => m[r][c]);
  runs((c, r) => m[r][c]);
  for (let r = 0; r < size - 1; r++) {
    for (let c = 0; c < size - 1; c++) {
      const v = m[r][c];
      if (v === m[r][c + 1] && v === m[r + 1][c] && v === m[r + 1][c + 1]) score += 3;
    }
  }
  let dark = 0;
  for (const row of m) for (const v of row) dark += v;
  score += 10 * Math.floor(Math.abs((dark * 100) / (size * size) - 50) / 5);
  return score;
}

/**
 * The QR for `text`: `{ size, modules }`, modules[row][col] is 1 for dark.
 * Throws when the text is longer than version 6 holds at level M.
 */
export function qrMatrix(text) {
  const bytes = new TextEncoder().encode(text);
  let version = 0;
  for (let v = 1; v <= 6 && !version; v++) if (ECC[v][0] * 8 - 12 >= bytes.length * 8) version = v;
  if (!version) throw new Error("too long for this QR encoder");

  const data = codewords(bytes, version);
  const { m, fixed } = baseMatrix(version);
  let best = 0;
  let bestScore = Infinity;
  for (let mask = 0; mask < 8; mask++) {
    const trial = m.map((row) => Uint8Array.from(row));
    placeData(trial, fixed, data, mask);
    writeFormat(trial, mask);
    const score = penalty(trial);
    if (score < bestScore) {
      bestScore = score;
      best = mask;
    }
  }
  const out = m.map((row) => Uint8Array.from(row));
  placeData(out, fixed, data, best);
  writeFormat(out, best);
  return { size: out.length, modules: out };
}
