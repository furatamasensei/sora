// Several brains can hear the same "hey sora": the laptop and the phone. Each claims an utterance on
// the LAN; the device nearest the user answers (the phone, then the laptop), and clarity only decides
// between two of the same kind. A brain waits for rival claims only when it has heard another brain
// lately. A port of core/src/claim.rs, wire-compatible with the Rust brains still on the LAN.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const int _port = 47474;

/// How long an utterance waits for rival claims (they arrive within milliseconds on a LAN; the
/// devices' VADs close the same sentence up to ~200 ms apart).
const Duration _window = Duration(milliseconds: 300);

/// Claims whose speech ended this close to ours (wall clock, NTP-synced devices) are the same
/// sentence. Matched by when the speech ended, not when the claim arrived: a slow STT can delay a
/// claim by seconds.
const int _sameMs = 1000;
const Duration _helloEvery = Duration(seconds: 20);
const Duration _sweepEvery = Duration(seconds: 300);
const Duration _peerFor = Duration(seconds: 60);
const Duration _seenFor = Duration(seconds: 30);

final _space = RegExp(r'\s+');

/// Speech loudness over that mic's own noise floor (a far mic hears the voice quieter, the room the same).
double clarity(Int16List pcm, double noise) {
  var sum = 0.0;
  for (final v in pcm) {
    sum += v * v;
  }
  final rms = math.sqrt(sum / (pcm.isEmpty ? 1 : pcm.length));
  return rms / (noise > 1.0 ? noise : 1.0);
}

/// Unix ms when the speech ended ([tailSecs] of silence ago).
int endedMs(double tailSecs) =>
    DateTime.now().millisecondsSinceEpoch - (tailSecs * 1000).toInt();

/// Primary key: the phone, then the laptop. Loudness is not comparable across devices (a desk mic's
/// AGC always beats a phone in hand), so priority decides first.
int _rank(String device) => device == 'hp' ? 2 : 1;

class _Claim {
  _Claim(this.dev, this.score, this.end, this.got);

  final String dev;
  final double score;
  final int end;
  final DateTime got;
}

/// The claims heard lately and the pure decisions on them (no socket, so tests drive it directly).
class Claims {
  final _seen = <_Claim>[];
  DateTime? _peer;

  /// Each brain heard from, and when last.
  final _devices = <String, DateTime>{};

  /// A datagram from the LAN (ours echo back too: ignored).
  void heard(String msg, String me, DateTime now) {
    final w = msg.trim().split(_space).where((s) => s.isNotEmpty).toList();
    if (w.length >= 2 && w[1] == me) return;
    if (w.length == 4 && w[0] == 'sora-claim') {
      final score = double.tryParse(w[2]);
      final end = int.tryParse(w[3]);
      if (score == null || end == null) return;
      _seen.add(_Claim(w[1], score, end, now));
    } else if (w.length != 2 || w[0] != 'sora-here') {
      return;
    }
    _peer = now;
    _devices[w[1]] = now;
    final cutoff = now.subtract(_seenFor);
    _seen.removeWhere((c) => c.got.isBefore(cutoff));
  }

  /// Another brain was heard from lately, so claims are worth waiting for.
  bool hasPeers(DateTime now) {
    final p = _peer;
    return p != null && now.difference(p) < _peerFor;
  }

  /// Brains heard from lately ("laptop", "hp"), for the UI's device icons.
  List<String> devices(DateTime now) => [
        for (final d in _devices.entries)
          if (now.difference(d.value) < _peerFor) d.key,
      ];

  static bool _same(_Claim c, int end) => (c.end - end).abs() < _sameMs;

  String rivals(int end) {
    final best = <String, double>{};
    for (final c in _seen.where((c) => _same(c, end))) {
      final s = best[c.dev];
      if (s == null || c.score > s) best[c.dev] = c.score;
    }
    return best.entries.map((e) => '${e.key} ${e.value.toStringAsFixed(1)}').join(', ');
  }

  /// The sentence that ended at [end], which we claimed at [claimed], is someone else's to answer:
  /// their device is nearer the user ([_rank]), or the same kind and they heard it more clearly (equal
  /// clarity: by device name, so exactly one of two equal-rank equal-score devices answers), or they
  /// claimed it more than [_window] before us, so they have already gone ahead without seeing our claim.
  bool beaten(String me, double score, int end, DateTime claimed) {
    final mine = _rank(me);
    return _seen.where((c) => _same(c, end)).any((c) {
      final theirs = _rank(c.dev);
      return theirs > mine ||
          (theirs == mine && (c.score > score || (c.score == score && c.dev.compareTo(me) > 0))) ||
          c.got.add(_window).isBefore(claimed);
    });
  }
}

/// The LAN side: broadcast our claims, collect the others'.
class LanClaim {
  LanClaim._(this._sock, this.me);

  final RawDatagramSocket _sock;
  final String me;

  /// What the others said; see [Claims].
  final claims = Claims();

  /// Brains heard from, by address: also sent to directly, since some routers don't pass broadcasts
  /// between two WiFi clients (seen: laptop and phone never got each other's).
  final _peers = <InternetAddress>{};
  DateTime? _hello;
  DateTime? _sweep;

  /// Datagrams received (ours included): shows in the log whether the LAN reaches us at all.
  int _got = 0;

  /// [me] is this brain's device name ("hp", "laptop"), as the other brains know it. Throws when the
  /// port is taken (another brain is already listening here).
  static Future<LanClaim> start(String me) async {
    final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, _port, reuseAddress: false);
    sock.broadcastEnabled = true;
    final lan = LanClaim._(sock, me);
    sock.listen((_) {
      Datagram? d;
      while ((d = sock.receive()) != null) {
        lan._heard(d!);
      }
    });
    return lan;
  }

  void _heard(Datagram d) {
    _got += 1;
    final String msg;
    try {
      msg = utf8.decode(d.data);
    } on FormatException {
      return;
    }
    // Our own datagrams echo back: a device is never its own peer (the Rust side filters by own IP).
    final w = msg.trim().split(_space).where((s) => s.isNotEmpty).toList();
    if (msg.startsWith('sora-') && !(w.length > 1 && w[1] == me)) _peers.add(d.address);
    claims.heard(msg, me, DateTime.now());
  }

  void _say(String msg) {
    final b = utf8.encode(msg);
    _sock.send(b, InternetAddress('255.255.255.255'), _port);
    for (final ip in _peers) {
      _sock.send(b, ip, _port);
    }
  }

  /// Call while listening: lets the others know a brain is here (so they wait for claims).
  void tick() {
    final now = DateTime.now();
    final h = _hello;
    if (h != null && now.difference(h) < _helloEvery) return;
    _hello = now;
    final msg = 'sora-here $me';
    _say(msg);
    final s = _sweep;
    if (s != null && now.difference(s) < _sweepEvery) return;
    _sweep = now;
    unawaited(_sweepSubnet(msg));
  }

  /// Finds brains the broadcast doesn't reach: knock on every address of our /24 directly (each one
  /// costs an ARP query, so only every few minutes).
  // shortcut: assumes a /24 home LAN and the first IPv4 interface; read the real netmask if larger LANs matter.
  Future<void> _sweepSubnet(String msg) async {
    final ip = await _ownIp();
    if (ip == null) return;
    final o = ip.rawAddress;
    final b = utf8.encode(msg);
    for (var d = 1; d <= 254; d++) {
      if (d == o[3]) continue;
      _sock.send(
        b,
        InternetAddress.fromRawAddress(
          Uint8List.fromList([o[0], o[1], o[2], d]),
          type: InternetAddressType.IPv4,
        ),
        _port,
      );
    }
  }

  static Future<InternetAddress?> _ownIp() async {
    for (final n in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in n.addresses) {
        if (!a.isLoopback && !a.address.startsWith('169.254.')) return a;
      }
    }
    return null;
  }

  /// Announces the sentence that ended at [end] ([endedMs]). True when another device should answer
  /// it instead; waits [_window] for rival claims only when a brain was heard lately.
  Future<bool> claim(double score, int end) async {
    final at = DateTime.now();
    _say('sora-claim $me ${score.toStringAsFixed(3)} $end');
    if (!claims.hasPeers(at)) return false;
    await Future<void>.delayed(_window);
    return claims.beaten(me, score, end, at);
  }

  /// Brains heard from lately ("laptop", "hp"), for the UI's device icons.
  List<String> devices() => claims.devices(DateTime.now());

  /// Log line for the decision on the sentence that ended at [end].
  String verdict(double score, int end) =>
      '🤝 klaim: $me ${score.toStringAsFixed(1)} vs [${claims.rivals(end)}] ($_got paket LAN)';

  void close() => _sock.close();
}