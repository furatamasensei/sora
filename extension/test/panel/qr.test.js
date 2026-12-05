// The QR encoder's structure: a 57-byte login code is version 4 (33x33), it is deterministic, and
// the format strip is a valid level-M codeword. A phone scan is the end-to-end check.
// Run with: node --test extension/test/
import test from "node:test";
import assert from "node:assert/strict";

import { qrMatrix } from "../../panel/qr.js";

const LOGIN = "sorarin-login:" + "A".repeat(43); // 57 bytes, exactly what a sign-in QR carries

test("a login code is version 4", () => {
  assert.equal(qrMatrix(LOGIN).size, 33);
});

test("the same text always gives the same code", () => {
  const a = qrMatrix(LOGIN).modules;
  const b = qrMatrix(LOGIN).modules;
  assert.deepEqual(
    a.map((row) => Array.from(row)),
    b.map((row) => Array.from(row)),
  );
});

test("the three finder patterns are where a scanner looks", () => {
  const { size, modules } = qrMatrix(LOGIN);
  for (const [r0, c0] of [[0, 0], [0, size - 7], [size - 7, 0]]) {
    for (let r = 0; r < 7; r++) {
      for (let c = 0; c < 7; c++) {
        const edge = r === 0 || r === 6 || c === 0 || c === 6;
        const centre = r >= 2 && r <= 4 && c >= 2 && c <= 4;
        assert.equal(modules[r0 + r][c0 + c], edge || centre ? 1 : 0, `finder at ${r0},${c0} module ${r},${c}`);
      }
    }
  }
});

test("the timing rows alternate and the dark module is dark", () => {
  const { size, modules } = qrMatrix(LOGIN);
  for (let i = 8; i < size - 8; i++) {
    assert.equal(modules[6][i], i % 2 === 0 ? 1 : 0);
    assert.equal(modules[i][6], i % 2 === 0 ? 1 : 0);
  }
  assert.equal(modules[size - 8][8], 1);
});

test("both format strips carry a valid level-M codeword", () => {
  const { size, modules } = qrMatrix(LOGIN);
  const first = [];
  for (let i = 0; i <= 5; i++) first.push(modules[i][8]);
  first.push(modules[7][8], modules[8][8], modules[8][7]);
  for (let i = 9; i < 15; i++) first.push(modules[8][14 - i]);
  const second = [];
  for (let i = 0; i < 8; i++) second.push(modules[8][size - 1 - i]);
  for (let i = 8; i < 15; i++) second.push(modules[size - 15 + i][8]);

  const value = (bits) => bits.reduce((acc, bit, i) => acc | (bit << i), 0) ^ 0b101010000010010;
  const a = value(first);
  const b = value(second);
  assert.equal(a, b, "the two format copies agree");
  assert.equal(a >> 13, 0b00, "level M is 00");

  // the 15-bit value must divide by the format generator with no remainder
  let rem = a;
  for (let i = 14; i >= 10; i--) if ((rem >>> i) & 1) rem ^= 0b10100110111 << (i - 10);
  assert.equal(rem, 0);
});

test("text that will not fit is refused rather than cut", () => {
  assert.throws(() => qrMatrix("x".repeat(108)));
});
