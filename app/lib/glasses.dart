// Pairing the glasses to this account: the phone shows a QR (WiFi + one-time code from the server), the
// unpaired glasses read it with their camera and claim themselves (firmware/src/pairing.rs). While they
// look, they send what their camera sees over Bluetooth (bridge.dart `scan`), so the user can aim.
import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'bridge.dart';
import 'session.dart';

/// What the pairing QR holds; the glasses read it with `yui_core::pairing::parse_qr`.
String pairingPayload(String ssid, String password, String code) =>
    jsonEncode({'s': ssid, 'p': password, 'c': code});

String _refusal(int status, dynamic body) =>
    body is Map && body['error'] != null ? '${body['error']}' : 'server menolak ($status)';

/// The account's glasses: when they were paired, unpairing, and pairing new ones.
class GlassesPage extends StatefulWidget {
  const GlassesPage({super.key, required this.bridge, required this.signedOut});
  final Bridge? bridge;

  /// The session was refused: the caller signs in again.
  final VoidCallback signedOut;

  @override
  State<GlassesPage> createState() => _GlassesPageState();
}

class _GlassesPageState extends State<GlassesPage> {
  List? _devices;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _signedOut() {
    Navigator.pop(context);
    widget.signedOut();
  }

  Future<void> _load() async {
    try {
      final (st, b) = await api('GET', '/devices');
      if (!mounted) return;
      if (st == 401) return _signedOut();
      setState(() {
        if (st == 200 && b is List) {
          _devices = b;
          _error = '';
        } else {
          _error = _refusal(st, b);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal memuat: $e');
    }
  }

  Future<void> _unpair(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Lepas pasangan?'),
        content: const Text('Kacamata ini lupa WiFi dan akunmu, lalu perlu dipasangkan lagi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lepas')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final (st, b) = await api('DELETE', '/devices/$id');
      if (!mounted) return;
      if (st == 401) return _signedOut();
      if (st != 204) return setState(() => _error = _refusal(st, b));
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal melepas: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final devices = _devices;
    return Scaffold(
      appBar: AppBar(title: const Text('Kacamata')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          if (_error.isNotEmpty)
            Text(_error, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error))
          else if (devices == null)
            const Text('Memuat…')
          else if (devices.isEmpty)
            const Text('Belum ada kacamata'),
          for (final d in devices ?? const [])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(TablerIcons.eyeglass),
              title: Text('Kacamata ${d['id']}'),
              subtitle: Text('Tersambung sejak ${_date(d['paired_at'])}'),
              trailing: TextButton(onPressed: () => _unpair('${d['id']}'), child: const Text('Lepas pasangan')),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PairingPage(bridge: widget.bridge, signedOut: widget.signedOut)),
              );
              await _load();
            },
            child: const Text('Pasangkan kacamata'),
          ),
        ],
      ),
    );
  }
}

String _date(dynamic secs) {
  final d = DateTime.fromMillisecondsSinceEpoch(((secs as num?) ?? 0).toInt() * 1000);
  return '${d.day}/${d.month}/${d.year}';
}

/// WiFi name and password → a one-time code → the QR, with the glasses' camera view under it. Closes with
/// true once the server lists glasses paired after the code was made.
class PairingPage extends StatefulWidget {
  const PairingPage({super.key, required this.bridge, required this.signedOut});
  final Bridge? bridge;
  final VoidCallback signedOut;

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  final _ssid = TextEditingController();
  final _pass = TextEditingController();
  String? _payload;
  String _error = '';
  bool _busy = false;
  int _since = 0;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Android names the WiFi only with the location permission (onboarding asks for it), in quotes.
    NetworkInfo().getWifiName().then((n) {
      final s = n?.replaceAll('"', '');
      if (mounted && s != null && !s.startsWith('<') && _ssid.text.isEmpty) _ssid.text = s; // "<unknown ssid>"
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ssid.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _signedOut() {
    _poll?.cancel();
    Navigator.pop(context);
    widget.signedOut();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final (st, b) = await api('POST', '/devices/pair-code');
      if (!mounted) return;
      if (st == 401) return _signedOut();
      if (st == 200 && b is Map && b['code'] is String) {
        // shortcut: phone clock minus a minute for skew; compare against the server's list if that misfires
        _since = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60;
        setState(() => _payload = pairingPayload(_ssid.text.trim(), _pass.text, b['code'] as String));
        _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
      } else {
        setState(() => _error = _refusal(st, b));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal membuat kode: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    try {
      final (st, b) = await api('GET', '/devices');
      if (!mounted || _poll?.isActive != true) return;
      if (st == 401) return _signedOut();
      if (st == 200 && b is List && b.any((d) => d is Map && ((d['paired_at'] as num?) ?? 0) >= _since)) {
        _poll?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kacamata tersambung')));
        Navigator.pop(context, true);
      }
    } catch (_) {} // a missed poll is retried 2 s later
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final payload = _payload;
    return Scaffold(
      appBar: AppBar(title: const Text('Pasangkan kacamata')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          if (payload == null) ...[
            TextField(controller: _ssid, decoration: const InputDecoration(labelText: 'Nama WiFi')),
            TextField(
              controller: _pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Kata sandi WiFi'),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _make, child: Text(_busy ? 'Membuat…' : 'Buat QR')),
            const SizedBox(height: 16),
            // where the QR will be; the server's refusal shows here meanwhile
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  _error.isEmpty ? 'QR muncul di sini' : _error,
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: _error.isEmpty ? null : c.error),
                ),
              ),
            ),
          ] else ...[
            // white all around: the quiet zone the scanner needs, in the dark theme too
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              child: QrImageView(data: payload, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 12),
            Text('Arahkan kacamata ke QR ini', style: t.bodyLarge, textAlign: TextAlign.center),
          ],
          const SizedBox(height: 24),
          Text('Yang dilihat kacamata', style: t.titleMedium),
          const SizedBox(height: 8),
          _CameraView(widget.bridge),
        ],
      ),
    );
  }
}

/// The glasses' latest scan thumbnail, blown up with hard pixel edges.
class _CameraView extends StatelessWidget {
  const _CameraView(this.bridge);
  final Bridge? bridge;

  @override
  Widget build(BuildContext context) {
    const waiting = Text('Menunggu kacamata… dekatkan HP ke kacamata');
    final b = bridge;
    if (b == null) return waiting;
    return ValueListenableBuilder(
      valueListenable: b.scan,
      builder: (_, s, _) =>
          s == null ? waiting : AspectRatio(aspectRatio: s.$1 / s.$2, child: CustomPaint(painter: _Gray(s))),
    );
  }
}

/// One rect per pixel: nearest-neighbour scaling without decoding an image every frame.
class _Gray extends CustomPainter {
  _Gray(this.s);
  final (int, int, List<int>) s;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h, px) = s;
    final (cw, ch) = (size.width / w, size.height / h);
    final p = Paint()..isAntiAlias = false;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = px[y * w + x];
        canvas.drawRect(Rect.fromLTWH(x * cw, y * ch, cw, ch), p..color = Color.fromARGB(255, v, v, v));
      }
    }
  }

  @override
  bool shouldRepaint(_Gray old) => old.s != s;
}
