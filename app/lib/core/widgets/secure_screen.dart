// Blanks screenshots and the Recents thumbnail while a page showing a one-time secret (a login or pairing QR) is
// open. Only Android has the flag; elsewhere the call is ignored.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class SecureScreen extends StatefulWidget {
  const SecureScreen({super.key, required this.child});

  final Widget child;

  @override
  State<SecureScreen> createState() => _SecureScreenState();
}

class _SecureScreenState extends State<SecureScreen> {
  static const _channel = MethodChannel('sora/secure');

  @override
  void initState() {
    super.initState();
    _set(true);
  }

  @override
  void dispose() {
    _set(false);
    super.dispose();
  }

  static Future<void> _set(bool on) async {
    try {
      await _channel.invokeMethod<void>('set', on);
    } catch (_) {
      // not Android, or no activity to guard
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
