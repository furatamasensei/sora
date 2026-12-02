import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/l10n_check.dart';

void main() {
  test('every key exists in the four ARBs with the same placeholders', () {
    final report = checkL10n();
    expect(report.missing, isEmpty, reason: report.missing.join('\n'));
    expect(report.placeholders, isEmpty, reason: report.placeholders.join('\n'));
  });

  test('no hard-coded user text in lib', () {
    final report = checkL10n();
    expect(report.hardcoded, isEmpty, reason: report.hardcoded.take(20).join('\n'));
  });

  test('finds a missing key, a changed placeholder and user text', () {
    final dir = Directory.systemTemp.createTempSync('l10n_check');
    addTearDown(() => dir.deleteSync(recursive: true));
    final l10n = Directory('${dir.path}/lib/l10n')..createSync(recursive: true);
    File('${l10n.path}/app_en.arb').writeAsStringSync(jsonEncode({
      '@@locale': 'en',
      'hi': 'Hi {name}',
      '@hi': {
        'placeholders': {
          'name': {'type': 'String'},
        },
      },
      'bye': 'Bye',
    }));
    File('${l10n.path}/app_id.arb').writeAsStringSync(jsonEncode({'@@locale': 'id', 'hi': 'Halo {nama}'}));
    File('${l10n.path}/app_ja.arb').writeAsStringSync(jsonEncode({'@@locale': 'ja', 'hi': 'こんにちは {name}', 'bye': 'さようなら'}));
    File('${l10n.path}/app_pt.arb').writeAsStringSync(jsonEncode({'@@locale': 'pt', 'hi': 'Oi {name}', 'bye': 'Tchau'}));
    File('${dir.path}/lib/page.dart').writeAsStringSync(
      "Widget a() => Text('Hapus');\n"
      "void b() => debugPrint('yang ini hanya log');\n"
      "Widget c() => const Text('Sora'); // l10n-ignore\n"
      "void d(r) => r.write('<p class=\"x\">Done, go back.</p>');\n",
    );

    final report = checkL10n(dir);
    expect(report.missing.join('\n'), contains('app_id.arb'));
    expect(report.placeholders.join('\n'), contains('nama'));
    expect(report.hardcoded, hasLength(2));
    expect(report.hardcoded.map((f) => f.line), [1, 4]);
    expect(report.hardcoded.first.text, contains('Hapus'));
    expect(report.hardcoded.last.text, contains('Done, go back'));
  });
}
