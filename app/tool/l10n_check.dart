// Checks the four ARB catalogues against the English template and lists user-facing text still hard-coded in
// lib/. Run from app/: `dart tool/l10n_check.dart` (exit code 1 when something is wrong).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// English first (the template), then every other language; each key must exist in all of them.
const arbFiles = ['app_en.arb', 'app_id.arb', 'app_ja.arb', 'app_pt.arb'];

class Finding {
  const Finding(this.file, this.line, this.text);
  final String file;
  final int line;
  final String text;

  @override
  String toString() => '$file:$line: $text';
}

class L10nReport {
  final missing = <String>[];
  final placeholders = <String>[];
  final hardcoded = <Finding>[];

  bool get clean => missing.isEmpty && placeholders.isEmpty && hardcoded.isEmpty;

  String summary() {
    final out = StringBuffer();
    if (missing.isNotEmpty) {
      out.writeln('Keys missing from a catalogue:');
      for (final m in missing) {
        out.writeln('  $m');
      }
    }
    if (placeholders.isNotEmpty) {
      out.writeln('Placeholders that differ from the template:');
      for (final p in placeholders) {
        out.writeln('  $p');
      }
    }
    out.writeln('Hard-coded user text: ${hardcoded.length}');
    for (final f in hardcoded) {
      out.writeln('  $f');
    }
    final perDirectory = <String, int>{};
    for (final f in hardcoded) {
      final parts = f.file.split('/');
      final dir = parts.length > 3 ? parts.take(3).join('/') : f.file;
      perDirectory[dir] = (perDirectory[dir] ?? 0) + 1;
    }
    if (perDirectory.isNotEmpty) {
      out.writeln('Per directory:');
      final sorted = perDirectory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      for (final e in sorted) {
        out.writeln('  ${e.key}: ${e.value}');
      }
    }
    return out.toString();
  }
}

/// The whole check for the app rooted at [root] (default: the current directory, i.e. app/).
L10nReport checkL10n([Directory? root]) {
  final app = root ?? Directory.current;
  final report = L10nReport();
  _checkArbs(Directory('${app.path}/lib/l10n'), report);
  _scanLib(Directory('${app.path}/lib'), app.path, report);
  return report;
}

void _checkArbs(Directory dir, L10nReport report) {
  final catalogues = <String, Map<String, Object?>>{};
  for (final name in arbFiles) {
    final file = File('${dir.path}/$name');
    if (!file.existsSync()) {
      report.missing.add('$name: file not found');
      continue;
    }
    try {
      catalogues[name] = (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>();
    } on FormatException catch (e) {
      report.missing.add('$name: not valid JSON (${e.message})');
    }
  }
  final template = catalogues[arbFiles.first];
  if (template == null) return;
  final keys = template.keys.where((k) => !k.startsWith('@')).toList()..sort();
  for (final name in arbFiles.skip(1)) {
    final catalogue = catalogues[name];
    if (catalogue == null) continue;
    final theirs = catalogue.keys.where((k) => !k.startsWith('@')).toSet();
    for (final key in keys) {
      if (!theirs.contains(key)) report.missing.add('$name: $key');
    }
    for (final key in theirs) {
      if (!keys.contains(key)) report.missing.add('${arbFiles.first}: $key (only in $name)');
    }
  }
  for (final name in arbFiles.skip(1)) {
    final catalogue = catalogues[name];
    if (catalogue == null) continue;
    for (final key in keys) {
      final message = catalogue[key];
      if (message is! String) continue;
      final want = _templatePlaceholders(template, key);
      final got = _placeholdersIn(message);
      if (want.length != got.length || !want.containsAll(got)) {
        report.placeholders.add('$name: $key has {${got.join('}, {')}}, the template has {${want.join('}, {')}}');
      }
    }
  }
}

Set<String> _templatePlaceholders(Map<String, Object?> arb, String key) {
  final meta = arb['@$key'];
  if (meta is Map && meta['placeholders'] is Map) {
    return (meta['placeholders'] as Map).keys.cast<String>().toSet();
  }
  final message = arb[key];
  return message is String ? _placeholdersIn(message) : <String>{};
}

/// `{name}` and `{name, plural, …}`; the text inside a plural branch (`=1{one task}`) is not a placeholder.
Set<String> _placeholdersIn(String message) =>
    RegExp(r'\{([A-Za-z_]\w*)\s*[,}]').allMatches(message).map((m) => m[1]!).toSet();

void _scanLib(Directory lib, String appPath, L10nReport report) {
  final prefix = appPath.replaceAll('\\', '/');
  final files = lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    final path = file.path.replaceAll('\\', '/');
    // generated catalogues and rinf's bindings are not source anyone edits
    if (path.contains('/lib/l10n/app_localizations') || path.contains('/src/bindings/')) continue;
    final source = file.readAsStringSync();
    final lineStarts = <int>[0];
    for (var i = 0; i < source.length; i++) {
      if (source[i] == '\n') lineStarts.add(i + 1);
    }
    final rel = path.startsWith(prefix) ? path.substring(prefix.length + 1) : path;
    for (final literal in _stringLiterals(source)) {
      // interpolations are code, not words (a literal cut at a quote inside `${...}` leaves an unterminated one)
      final words = literal.text.replaceAll(RegExp(r'\$\{[^}]*(}|$)|\$\w+'), '');
      if (!RegExp('[A-Za-z]').hasMatch(words)) continue;
      final before = source.substring(math.max(0, literal.offset - 160), literal.offset);
      if (_isLog(before)) continue;
      final line = _lineOf(lineStarts, literal.offset);
      final sourceLine = source.substring(lineStarts[line - 1], line < lineStarts.length ? lineStarts[line] : source.length);
      if (sourceLine.contains('// l10n-ignore')) continue;
      if (_allowedValues.contains(literal.text.trim())) continue;
      if (_looksUserFacing(before) || _indonesian.hasMatch(literal.text) || _markupText.hasMatch(words)) {
        report.hardcoded.add(Finding(rel, line, "'${literal.text}'"));
      }
    }
  }
  report.hardcoded.sort((a, b) => a.file == b.file ? a.line.compareTo(b.line) : a.file.compareTo(b.file));
}

int _lineOf(List<int> starts, int offset) {
  var lo = 0;
  var hi = starts.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (starts[mid] <= offset) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo + 1;
}

class _Literal {
  const _Literal(this.offset, this.text);
  final int offset;
  final String text;
}

/// Every string literal in [source], skipping comments; [offset] is where its opening quote is.
List<_Literal> _stringLiterals(String source) {
  final out = <_Literal>[];
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (c == '/' && i + 1 < source.length && source[i + 1] == '/') {
      final newline = source.indexOf('\n', i);
      i = newline < 0 ? source.length : newline;
      continue;
    }
    if (c == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    if (c != "'" && c != '"') {
      i++;
      continue;
    }
    final raw = i > 0 && source[i - 1] == 'r';
    final triple = source.startsWith(c * 3, i);
    final quote = triple ? c * 3 : c;
    final start = i + quote.length;
    var j = start;
    final text = StringBuffer();
    while (j < source.length) {
      if (source.startsWith(quote, j)) break;
      if (!raw && !triple && source[j] == '\n') break;
      if (!raw && source[j] == '\\' && j + 1 < source.length) {
        text.write(source[j + 1] == 'n' ? '\n' : source[j + 1]);
        j += 2;
        continue;
      }
      text.write(source[j]);
      j++;
    }
    out.add(_Literal(i, text.toString()));
    i = j + quote.length;
  }
  return out;
}

/// Text that is the same in every language.
const _allowedValues = {
  'Sora',
  'Google',
  'Google Calendar',
  'Gmail',
  'Google Play',
  'Atomik Labs',
  'English (US)',
  '日本語',
  'Português (Brasil)',
  'Bahasa Indonesia',
  // server codes, not text anyone reads
  'subscription_inactive',
  'quota_exceeded',
  'langganan',
  'kuota',
};

/// The named arguments and widgets that put text on screen.
const _uiParams = {
  'title:',
  'subtitle:',
  'label:',
  'labelText:',
  'hintText:',
  'helperText:',
  'errorText:',
  'tooltip:',
  'message:',
  'semanticLabel:',
  'content:',
  'notificationTitle:',
  'notificationText:',
  'channelName:',
  'body:',
  'action:',
};

bool _looksUserFacing(String before) {
  final text = before.trimRight();
  if (text.endsWith('Text(') || text.endsWith('Text.rich(') || text.endsWith('TextSpan(')) return true;
  final named = RegExp(r'([A-Za-z_]\w*)\s*:\s*$').firstMatch(text);
  return named != null && _uiParams.contains('${named[1]}:');
}

bool _isLog(String before) {
  final text = before.trimRight();
  return text.endsWith('debugPrint(') || text.endsWith('print(') || text.endsWith('log(') || text.endsWith('report(');
}

/// Words between tags in a markup string (an HTML page the app serves, a rich-text snippet): `<p>Done</p>`.
final _markupText = RegExp(r'<[A-Za-z][^<>]*>[^<>]*[A-Za-z][^<>]*</');

final _indonesian = RegExp(
  r'\b(' +
      const [
        'kamu', 'belum', 'tidak', 'nggak', 'coba', 'dulu', 'yang', 'untuk', 'sudah', 'lagi',
        'aku', 'bisa', 'punya', 'dengan', 'atau', 'dari', 'akan', 'masih', 'saja', 'juga',
        'harus', 'tanpa', 'mau', 'gagal', 'hapus', 'simpan', 'batal', 'keluar', 'masuk', 'pilih',
        'semua', 'hari', 'ini', 'itu', 'merekam', 'suara', 'perangkat', 'izin', 'kuota', 'langganan',
        'salah', 'berhasil', 'sebentar', 'nanti', 'sekarang', 'tanggal', 'bulan', 'tahun',
        'pemasukan', 'pengeluaran', 'utang', 'catatan', 'tugas',
      ].join('|') +
      r')\b',
  caseSensitive: false,
);

void main() {
  final report = checkL10n();
  stdout.write(report.summary());
  if (!report.clean) exitCode = 1;
}
