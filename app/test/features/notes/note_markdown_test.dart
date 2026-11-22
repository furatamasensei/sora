import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/notes/data/note_markdown.dart';

void main() {
  String roundtrip(String s) => deltaToMarkdown(markdownToDelta(s));

  test('formatting survives the editor', () {
    for (final s in ['# Judul', '**tebal** dan _miring_', '- satu\n- dua', '1. satu\n2. dua', '> kutipan', '- [ ] beli susu\n- [x] bayar listrik', '## Sub\nteks biasa\n\n> kutip\n- a\nlanjut', 'Harga target < 1 juta.', 'bintang \\* literal', 'pakai `kode` dan ~~coret~~ dan [link](https://a.b)']) {
      expect(roundtrip(s), s, reason: s);
    }
  });

  test('an image is a line of its own, kept as an attachment link', () {
    const md = 'sebelum\n![](att:abc-123)\nsesudah';
    final ops = markdownToDelta(md).toList();
    expect(ops.any((o) => o.data is Map && (o.data as Map)['image'] == 'att:abc-123'), isTrue);
    expect(roundtrip(md), md);
    expect(markdownToPlain(md), 'sebelum\nsesudah');
    // text and an image on one editor line still save as two lines; an image's own newline adds no blank line
    expect(deltaToMarkdown(Delta()..insert('teks')..insert({'image': 'att:i'})..insert('\nlagi\n')), 'teks\n![](att:i)\nlagi');
    expect(noteImages('a\n![](att:x1)\n![foto](local:y2)\n![](https://web/z.png)'), ['att:x1', 'local:y2']);
    // an upload placeholder becomes the stored image, or goes when the upload failed
    expect(replaceImage('a\n![](local:p1)\nb', 'local:p1', 'att:9'), 'a\n![](att:9)\nb');
    expect(replaceImage('a\n![](local:p1)\nb', 'local:p1', null), 'a\nb');
    expect(imageOffset(Delta()..insert('ab\n')..insert({'image': 'local:p1'})..insert('\n'), 'local:p1'), 3);
    expect(imageOffset(Delta()..insert('ab\n'), 'local:p1'), isNull);
  });

  test('a plain note keeps its lines', () {
    for (final s in ['Atomic Habits\nDeep Work\nLaskar Pelangi', 'Hadir: Donny, Sari\n\n1. Target demo\n2. Cek baterai', 'Parkir mall: lantai B2']) {
      expect(roundtrip(s), s, reason: s);
    }
  });
}
