import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/notes/data/note_markdown.dart';

void main() {
  String roundtrip(String s) => deltaToMarkdown(markdownToDelta(s));

  test('formatting survives the editor', () {
    for (final s in ['# Judul', '**tebal** dan _miring_', '- satu\n- dua', '1. satu\n2. dua', '> kutipan', '- [ ] beli susu\n- [x] bayar listrik', '## Sub\nteks biasa\n\n> kutip\n- a\nlanjut', 'Harga target < 1 juta.', 'bintang \\* literal', 'pakai `kode` dan ~~coret~~ dan [link](https://a.b)']) {
      expect(roundtrip(s), s, reason: s);
    }
  });

  test('a plain note keeps its lines', () {
    for (final s in ['Atomic Habits\nDeep Work\nLaskar Pelangi', 'Hadir: Donny, Sari\n\n1. Target demo\n2. Cek baterai', 'Parkir mall: lantai B2']) {
      expect(roundtrip(s), s, reason: s);
    }
  });
}
