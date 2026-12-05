import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

var _n = 0;

/// Keeps the last 5 clips as cache/stt-0..4.wav, with [label] (language and text) in cache/stt-<n>.txt.
void dumpStt(Uint8List wav, String label) {
  if (!kDebugMode) return;
  final i = _n++ % 5;
  try {
    final dir = Directory.systemTemp.path;
    File('$dir/stt-$i.wav').writeAsBytesSync(wav);
    File('$dir/stt-$i.txt').writeAsStringSync(label);
    debugPrint('🔎 stt klip disimpan: stt-$i.wav');
  } catch (_) {}
}
