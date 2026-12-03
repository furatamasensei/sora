import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/pinning.dart';

void main() {
  test('both embedded CAs match their documented pins', () {
    final intermediate = pemDer(intermediatePem);
    final root = pemDer(rootPem);
    expect(intermediate, isNotNull);
    expect(root, isNotNull);
    expect(spkiPin(intermediate!), intermediatePin);
    expect(spkiPin(root!), rootPin);
    expect(intermediatePin, isNot(rootPin));
  });

  test('the anchors are exactly the pinned CAs', () {
    final anchors = pinnedAnchors();
    expect(anchors, hasLength(pins.length));
    expect(anchors.every(isPinned), isTrue);
  });

  test('a foreign certificate is not pinned', () {
    // changing the last byte of the signature leaves the SPKI alone; changing a SPKI byte must drop the pin
    final cert = Uint8List.fromList(pemDer(intermediatePem)!);
    final key = spki(cert)!;
    key[key.length - 1] ^= 0xff; // the SPKI view shares the certificate's bytes
    expect(isPinned(cert), isFalse);
    expect(spkiPin(Uint8List.fromList(utf8.encode('not a certificate'))), isNull);
  });

  test('only the deployed https host is pinned', () {
    expect(isPinnedHost(Uri.parse('https://$pinnedHost')), isTrue);
    expect(isPinnedHost(Uri.parse('https://$pinnedHost/notes?x=1')), isTrue);
    expect(isPinnedHost(Uri.parse('http://127.0.0.1:8080/v1/openrouter')), isFalse);
    expect(isPinnedHost(Uri.parse('http://localhost:8080')), isFalse);
    expect(isPinnedHost(Uri.parse('https://$pinnedHost.evil.example')), isFalse);
    expect(isPinnedHost(Uri.parse('https://example.com')), isFalse);
  });

  test('the pinned client is built from the pinned anchors', () {
    expect(pinnedContext(), isA<SecurityContext>());
    expect(pinnedHttpClient(), isA<HttpClient>());
  });
}
