// Pairing the glasses to this account: the phone shows a QR (WiFi + one-time code from the server), the unpaired
// glasses read it with their camera and claim themselves (firmware/src/pairing.rs). While they look, they send what
// their camera sees (`PairFeed.scan`), so the user can aim.
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Where the pairing screen hears from the unpaired glasses: the phone over Bluetooth (glasses_bridge.dart), the
/// computer over USB (desktop_engine.dart).
abstract class PairFeed {
  /// What the camera sees: (width, height, 8-bit gray pixels).
  ValueNotifier<(int, int, Uint8List)?> get scan;

  /// Latest pairing progress: (state, Indonesian message). States: wifi, wifi_gagal, server, ditolak, gagal, berhasil.
  ValueNotifier<(String, String)?> get pairStatus;

  /// The pairing page is open (true) or closed: a link needed only for pairing comes and goes with it.
  void watching(bool on) {}
}

/// What the pairing QR holds; the glasses read it with `sora_core::pairing::parse_qr`.
String pairingPayload(String ssid, String password, String code) => jsonEncode({'s': ssid, 'p': password, 'c': code});
