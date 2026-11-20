// Signing a computer in with the phone: the computer shows a QR, the signed-in phone scans it (session.dart).
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'session.dart';

/// The computer's QR page: closes with the session token once the phone has approved the code.
class QrLoginPage extends StatefulWidget {
  const QrLoginPage({super.key});

  @override
  State<QrLoginPage> createState() => _QrLoginPageState();
}

class _QrLoginPageState extends State<QrLoginPage> {
  String? _code;
  String _error = '';
  bool _signingIn = false, _polling = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _newCode();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _newCode() async {
    try {
      final code = await newLoginCode();
      if (mounted) {
        setState(() {
          _code = code;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal membuat kode: $e');
    }
  }

  Future<void> _poll() async {
    if (_polling || _signingIn) return; // a slow server must not stack polls
    _polling = true;
    try {
      final code = _code;
      if (code == null) return await _newCode(); // the first one failed: keep trying
      final token = await pollLoginCode(code);
      if (token == null || !mounted) return;
      setState(() => _signingIn = true);
      Navigator.pop(context, token);
    } on LoginCodeExpired {
      await _newCode();
    } catch (e) {
      if (mounted) setState(() => _error = 'Tidak tersambung ke server: $e');
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final code = _code;
    return Scaffold(
      appBar: AppBar(leading: IconButton(icon: const Icon(TablerIcons.arrowLeft), onPressed: () => Navigator.pop(context))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                children: [
                  Text('Masuk dengan QR', style: t.headlineSmall),
                  const SizedBox(height: 32),
                  SizedBox.square(
                    dimension: 240,
                    child: code != null && !_signingIn
                        // white all around: the quiet zone the scanner needs, in the dark theme too
                        ? Container(
                            color: Colors.white,
                            padding: const EdgeInsets.all(16),
                            child: QrImageView(data: '$loginQrPrefix$code', backgroundColor: Colors.white, padding: EdgeInsets.zero),
                          )
                        : Center(child: Text(_signingIn ? 'Masuk…' : 'Membuat kode…', style: t.bodyLarge)),
                  ),
                  const SizedBox(height: 32),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '1. Buka Sorarin di HP\n2. ☰ → Tautkan komputer\n3. Arahkan kamera ke kode ini',
                      style: t.bodyLarge?.copyWith(height: 1.6),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Kode diperbarui otomatis', style: t.bodySmall),
                  if (_error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error, textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: c.error)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The phone's side: scans a computer's QR and signs that computer in to this account.
class ScanLoginPage extends StatefulWidget {
  const ScanLoginPage({super.key});

  @override
  State<ScanLoginPage> createState() => _ScanLoginPageState();
}

class _ScanLoginPageState extends State<ScanLoginPage> {
  final _scanner = MobileScannerController();
  String _status = 'Arahkan kamera ke QR di komputer';
  bool _busy = false, _done = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || _done) return;
    // any other QR (WiFi, links) is ignored: the camera keeps looking
    final code = capture.barcodes.map((b) => loginCodeFrom(b.rawValue ?? '')).nonNulls.firstOrNull;
    if (code == null) return;
    setState(() {
      _busy = true;
      _status = 'Menautkan…';
    });
    try {
      await approveLoginCode(code);
      await _scanner.stop();
      if (!mounted) return;
      setState(() {
        _done = true;
        _status = 'Komputer sudah masuk';
      });
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal: $e. Coba pindai lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Tautkan komputer')),
      body: Column(
        children: [
          Expanded(child: MobileScanner(controller: _scanner, onDetect: _onDetect)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_status, textAlign: TextAlign.center, style: t.bodyLarge),
          ),
        ],
      ),
    );
  }
}
