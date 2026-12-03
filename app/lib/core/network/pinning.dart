// Certificate pinning for the deployed Sorarin server.
//
// Trust is pinned to the Microsoft TLS G2 CA family the server's chain is issued under, never to a leaf: the leaf
// rotates every few weeks and installed apps must survive that. Two SPKIs are pinned: the interim that issues the
// current leaf and the family root as the backup that survives an interim rotation. Dart trusts only the CA
// certificates whose SPKI matches a documented pin, so a proxy's root or an unrelated public CA cannot read the
// account's traffic; hostname, dates and signatures are still checked by the TLS stack. Rotation:
// docs/cert-pinning.md.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// SPKI (base64 SHA-256) of the interim that issues the deployed server's leaf: Microsoft TLS G2 RSA CA OCSP 04.
const intermediatePin = 'Cgcdqp4tWwaW/5zVT0SzM3JVarwR9qZzaApjgFqeVic=';

/// SPKI (base64 SHA-256) of the CA family root, the backup that keeps an interim rotation working: Microsoft TLS RSA
/// Root G2. Its cross-certificate expires 2029-06-19; a new pin must ship before then.
const rootPin = 'SwPJlmyGOywAipWl7ZJUBwRIx7IZ0oMQL2psW26OKs0=';

/// Every documented pin.
const pins = {intermediatePin, rootPin};

/// The interim CA, PEM.
const intermediatePem = '''
$inter
''';

/// The CA family root, PEM (the cross-certificate the server sends; same key as the self-signed root).
const rootPem = '''
$root
''';

/// The deployed server's host, the only one pinned. A dev build points `SORARIN_SERVER` elsewhere, and plain HTTP is
/// never pinned.
const pinnedHost = 'sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io';

/// Whether this request URL goes to the pinned server.
bool isPinnedHost(Uri url) => url.scheme == 'https' && url.host == pinnedHost;

/// The DER inside a one-certificate PEM, or null when it does not decode.
Uint8List? pemDer(String pem) {
  final body = pem.split('\n').where((line) => !line.startsWith('-----')).join();
  try {
    return base64Decode(body);
  } catch (_) {
    return null;
  }
}

/// Base64 SHA-256 of a certificate's SubjectPublicKeyInfo, the value a pin is.
String? spkiPin(Uint8List cert) {
  final key = spki(cert);
  return key == null ? null : base64Encode(sha256.convert(key).bytes);
}

/// The DER of a certificate's SubjectPublicKeyInfo: what is hashed for a pin.
Uint8List? spki(Uint8List cert) {
  final outer = _der(cert, 0);
  if (outer == null || outer.tag != 0x30 || outer.end != cert.length) return null;
  final tbs = _der(cert, outer.content);
  if (tbs == null || tbs.tag != 0x30) return null;
  // version [0] (optional), serial, signature, issuer, validity, subject, subjectPublicKeyInfo
  var at = tbs.content;
  var item = _der(cert, at);
  if (item == null) return null;
  if (item.tag == 0xa0) {
    at = item.end;
    item = _der(cert, at);
    if (item == null) return null;
  }
  for (var i = 0; i < 4; i++) {
    at = _der(cert, at)?.end ?? -1;
    if (at < 0) return null;
  }
  final subject = _der(cert, at);
  final key = subject == null ? null : _der(cert, subject.end);
  if (key == null || key.tag != 0x30) return null;
  return Uint8List.sublistView(cert, key.start, key.end);
}

/// Whether a certificate is one of the pinned CAs.
bool isPinned(Uint8List cert) => pins.contains(spkiPin(cert));

/// The embedded CAs whose SPKI matches a documented pin: a mistyped or rotated certificate is dropped instead of
/// silently trusted.
List<Uint8List> pinnedAnchors() => [intermediatePem, rootPem].map(pemDer).whereType<Uint8List>().where(isPinned).toList();

/// A TLS context that trusts only the pinned CAs.
SecurityContext pinnedContext() {
  final context = SecurityContext(withTrustedRoots: false);
  for (final anchor in pinnedAnchors()) {
    context.setTrustedCertificatesBytes(anchor);
  }
  return context;
}

/// The client the app uses for the pinned server: untrusted certificates fail the handshake.
HttpClient pinnedHttpClient() => HttpClient(context: pinnedContext());

class _Der {
  const _Der(this.tag, this.start, this.content, this.end);
  final int tag;
  final int start;
  final int content;
  final int end;
}

/// One DER TLV at [at]; rejects lengths that run past the input.
_Der? _der(Uint8List input, int at) {
  if (at < 0 || at + 1 >= input.length) return null;
  final tag = input[at];
  final first = input[at + 1];
  var len = 0;
  var header = 2;
  if (first < 0x80) {
    len = first;
  } else {
    final n = first & 0x7f;
    if (n == 0 || n > 4 || at + 2 + n > input.length) return null;
    for (var i = 0; i < n; i++) {
      len = (len << 8) | input[at + 2 + i];
    }
    header = 2 + n;
  }
  final content = at + header;
  final end = content + len;
  return end <= input.length ? _Der(tag, at, content, end) : null;
}
