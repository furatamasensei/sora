// Pairing the glasses to this account: the phone shows a QR (WiFi + one-time code from the server), the
// unpaired glasses read it with their camera and claim themselves (firmware/src/pairing.rs). While they
// look, they send what their camera sees (`PairFeed.scan`), so the user can aim.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'home.dart' show wideLayout;
import 'session.dart';
import 'settings.dart' show Readable;

/// Where the pairing screen hears from the unpaired glasses: the phone over Bluetooth (bridge.dart), the
/// computer over USB (desktop.dart).
abstract class PairFeed {
  /// What the camera sees: (width, height, 8-bit gray pixels).
  ValueNotifier<(int, int, Uint8List)?> get scan;

  /// Latest pairing progress: (state, Indonesian message). States: wifi, wifi_gagal, server, ditolak, gagal, berhasil.
  ValueNotifier<(String, String)?> get pairStatus;

  /// The pairing page is open (true) or closed: a link needed only for pairing comes and goes with it.
  void watching(bool on) {}
}

/// What the pairing QR holds; the glasses read it with `yui_core::pairing::parse_qr`.
String pairingPayload(String ssid, String password, String code) => jsonEncode({'s': ssid, 'p': password, 'c': code});

String _refusal(int status, dynamic body) =>
    body is Map && body['error'] != null ? '${body['error']}' : 'server menolak ($status)';

/// The account's glasses: when they were paired, unpairing, and pairing new ones.
class GlassesPage extends StatefulWidget {
  const GlassesPage({super.key, required this.bridge, required this.signedOut});
  final PairFeed? bridge;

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
    // this route only: a 401 racing the pairing page's own may already have pushed the login page on top
    Navigator.removeRoute(context, ModalRoute.of(context)!);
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
      body: Readable(
        child: ListView(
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
                  MaterialPageRoute(
                    builder: (_) => PairingPage(bridge: widget.bridge, signedOut: widget.signedOut),
                  ),
                );
                if (await savedSession() != null) await _load(); // signed out on the pairing page: login is up
              },
              child: const Text('Pasangkan kacamata'),
            ),
          ],
        ),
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
  final PairFeed? bridge;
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

  /// paired_at per glasses id when the code was made: a new id or a newer pairing is ours.
  Map<String, dynamic> _before = {};
  Timer? _poll, _expiry;

  @override
  void initState() {
    super.initState();
    widget.bridge?.pairStatus.addListener(_buzz);
    widget.bridge?.watching(true);
    // Android names the WiFi only with the location permission (onboarding asks for it), in quotes.
    NetworkInfo().getWifiName().then((n) {
      final s = n?.replaceAll('"', '');
      if (mounted && s != null && !s.startsWith('<') && _ssid.text.isEmpty) _ssid.text = s; // "<unknown ssid>"
    }, onError: (_) {});
  }

  /// Buzz when the glasses have read the QR ("wifi" is their first state after a scan) and when pairing succeeds.
  void _buzz() {
    final s = widget.bridge?.pairStatus.value?.$1;
    if (s == 'wifi' || s == 'berhasil') HapticFeedback.heavyImpact();
  }

  /// After a failed attempt: back to the form (fix the WiFi password, new code), the glasses keep scanning.
  void _reset(PairFeed b) {
    _poll?.cancel();
    _expiry?.cancel();
    b.pairStatus.value = null;
    b.scan.value = null; // the frame from before the attempt is stale
    setState(() {
      _payload = null;
      _error = '';
    });
  }

  @override
  void dispose() {
    widget.bridge?.pairStatus.removeListener(_buzz);
    widget.bridge?.watching(false);
    _poll?.cancel();
    _expiry?.cancel();
    _ssid.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _signedOut() {
    _poll?.cancel();
    _expiry?.cancel();
    // this route only: the login page may already be on top
    Navigator.removeRoute(context, ModalRoute.of(context)!);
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
      if (st != 200 || b is! Map || b['code'] is! String) return setState(() => _error = _refusal(st, b));
      // the glasses can't pair before the QR shows, so this snapshot is from before any claim
      final (st2, list) = await api('GET', '/devices');
      if (!mounted) return;
      if (st2 == 401) return _signedOut();
      if (st2 != 200 || list is! List) return setState(() => _error = _refusal(st2, list));
      _before = {
        for (final d in list)
          if (d is Map) '${d['id']}': d['paired_at'],
      };
      setState(() => _payload = pairingPayload(_ssid.text.trim(), _pass.text, b['code'] as String));
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
      _expiry = Timer(Duration(seconds: (b['expires_in'] as num?)?.toInt() ?? 600), () {
        _poll?.cancel();
        if (mounted) {
          setState(() {
            _payload = null;
            _error = 'Kode kedaluwarsa, buat lagi';
          });
        }
      });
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
      if (st == 200 && b is List && b.any((d) => d is Map && _before['${d['id']}'] != d['paired_at'])) {
        _poll?.cancel();
        _expiry?.cancel();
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
    final form = <Widget>[
      if (payload == null) ...[
        TextField(
          controller: _ssid,
          decoration: const InputDecoration(labelText: 'Nama WiFi'),
        ),
        TextField(
          controller: _pass,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Kata sandi WiFi'),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _make, child: Text(_busy ? 'Membuat…' : 'Buat QR')),
        const SizedBox(height: 16),
      ],
    ];
    final qr = Expanded(
      child: LayoutBuilder(
        builder: (_, box) => Center(
          child: SizedBox.square(
            dimension: box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight,
            child: payload != null
                // white all around: the quiet zone the scanner needs, in the dark theme too
                ? Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(16),
                    child: QrImageView(data: payload, backgroundColor: Colors.white, padding: EdgeInsets.zero),
                  )
                : Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      _error.isEmpty ? 'QR muncul di sini' : _error,
                      textAlign: TextAlign.center,
                      style: t.bodyMedium?.copyWith(color: _error.isEmpty ? null : c.error),
                    ),
                  ),
          ),
        ),
      ),
    );
    // `wide`: the layout's own width decides, not the window's (the padding takes 48 px of it)
    List<Widget> view(bool wide) => [
      if (payload != null) ...[
        const SizedBox(height: 8),
        Text('Arahkan kacamata ke QR ini', style: t.bodyLarge, textAlign: TextAlign.center),
      ],
      const SizedBox(height: 16),
      Text('Yang dilihat kacamata', style: t.titleSmall),
      const SizedBox(height: 8),
      // bigger beside the QR on a wide screen, where there is room
      SizedBox(height: wide ? 320 : 140, child: _CameraView(widget.bridge)),
      if (widget.bridge case final b?)
        ValueListenableBuilder(
          valueListenable: b.pairStatus,
          builder: (_, p, _) {
            if (p == null) return const SizedBox.shrink();
            final failed = const {'wifi_gagal', 'ditolak', 'gagal'}.contains(p.$1);
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                children: [
                  Text(
                    p.$2,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: failed ? c.error : null),
                  ),
                  if (failed) TextButton(onPressed: () => _reset(b), child: const Text('Coba lagi')),
                ],
              ),
            );
          },
        ),
    ];
    // One screen, no scrolling: the QR and what the glasses see stay in view together while aiming. Wide (a
    // computer): side by side; narrow (a phone): the camera view under the QR.
    return Scaffold(
      appBar: AppBar(title: const Text('Pasangkan kacamata')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth >= wideLayout
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 32,
                  children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...form, qr]),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: view(true),
                      ),
                    ),
                  ],
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...form, qr, ...view(false)]),
        ),
      ),
    );
  }
}

/// The glasses' latest scan thumbnail, blown up with hard pixel edges.
class _CameraView extends StatelessWidget {
  const _CameraView(this.bridge);
  final PairFeed? bridge;

  @override
  Widget build(BuildContext context) {
    final b = bridge;
    // no link without the Bluetooth and mic permissions (the home screen starts it only with both)
    if (b == null) return const Text('Bluetooth atau izin belum aktif');
    return ValueListenableBuilder(
      valueListenable: b.scan,
      builder: (_, s, _) => s == null
          ? const Text('Menunggu gambar dari kacamata…')
          : Center(
              child: AspectRatio(
                aspectRatio: s.$1 / s.$2,
                child: CustomPaint(painter: _Gray(s)),
              ),
            ),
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
