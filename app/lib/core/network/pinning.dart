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
-----BEGIN CERTIFICATE-----
MIIHuDCCBaCgAwIBAgITMwAAAAsT5WZ9SptVgAAAAAAACzANBgkqhkiG9w0BAQwF
ADBRMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9u
MSIwIAYDVQQDExlNaWNyb3NvZnQgVExTIFJTQSBSb290IEcyMB4XDTI1MDgwMTIw
MDI1OVoXDTI5MDYwMzIwMDI1OVowVzELMAkGA1UEBhMCVVMxHjAcBgNVBAoTFU1p
Y3Jvc29mdCBDb3Jwb3JhdGlvbjEoMCYGA1UEAxMfTWljcm9zb2Z0IFRMUyBHMiBS
U0EgQ0EgT0NTUCAwNDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBAJw6
JAhaGJLyntVgzeLm+4BH20SuK91tEHAhFUUpqtLH3ObEQrGgjVLgT1w5VQY2TRfB
WGY04oVSn+Kk/sbewsI7hr/KrYcpBusdSR1fgdu3pKxWGtYSh/1fQEnioAxqhMZO
b98kuJqVdFpZf63pPBMVeEDM7NrviDZKkN7qYweUw4NqGq6Y5vFkgFopZwToVvQh
psVGjcjdAqu8BvBsR3gjuziwu/tNcbDfIsN/Gn75napBKtHeaN2VdCU4ZskWEcVZ
PSqxaLmTO2boPOH8p/8sa1DgwLnIcXOTsXe/7apNDgpV2xOccuBprYFM2iP5Bss/
7UKKhowN0gwVJdCGaOt4VqouXAizTTOATu41PC/Den3BZnJgaJD06/YI7BPXiZJf
XFL0h5V4sTbhs0JTbjo3NwfIc3Ueu11uZ8mafMtK88bN8E71hvsUNRlGPZeGcmTd
Qzbv1FeCACIMozrts2VwZfmCpbq40urAaIo1N6BA9f4CiWaoMPiUR2JXR7J7m4zH
lbzrmvbGjESJ2xbmHv3nifyBNTUw6i99iWRSs0YZNOM7V08KGCAx78X9ubEn9pdZ
NfsKwkTW0LLtVU0dV0h1EtfymGAWnsQGnNSufi5lx1PkIiUYMGNqkFfFlLT35U1M
DVTHH6k9TQpGCWLQIyJR4443TMX0AUCZBYLTorBTAgMBAAGjggKBMIICfTAOBgNV
HQ8BAf8EBAMCAYYwEAYJKwYBBAGCNxUBBAMCAQAwHQYDVR0OBBYEFFQMvOwY933x
A+KEvjRkRGfPdR9lMBMGA1UdIAQMMAowCAYGZ4EMAQICMBMGA1UdJQQMMAoGCCsG
AQUFBwMBMBkGCSsGAQQBgjcUAgQMHgoAUwB1AGIAQwBBMBIGA1UdEwEB/wQIMAYB
Af8CAQAwHwYDVR0jBBgwFoAU3pGGSLehMVkx8UtfB6nciHnaqHYwgasGA1UdHwSB
ozCBoDCBnaCBmqCBl4ZJaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9j
cmwvTWljcm9zb2Z0JTIwVExTJTIwUlNBJTIwUm9vdCUyMEcyLmNybIZKaHR0cDov
L2NybDIubWljcm9zb2Z0LmNvbS9wa2lvcHMvY3JsL01pY3Jvc29mdCUyMFRMUyUy
MFJTQSUyMFJvb3QlMjBHMi5jcmwwggEQBggrBgEFBQcBAQSCAQIwgf8wYwYIKwYB
BQUHMAKGV2h0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMvY2VydHMvTWlj
cm9zb2Z0JTIwVExTJTIwUlNBJTIwUm9vdCUyMEcyJTIwLSUyMHhzaWduLmNydDBp
BggrBgEFBQcwAoZdaHR0cDovL2NhaXNzdWVycy5taWNyb3NvZnQuY29tL3BraW9w
cy9jZXJ0cy9NaWNyb3NvZnQlMjBUTFMlMjBSU0ElMjBSb290JTIwRzIlMjAtJTIw
eHNpZ24uY3J0MC0GCCsGAQUFBzABhiFodHRwOi8vb25lb2NzcC5taWNyb3NvZnQu
Y29tL29jc3AwDQYJKoZIhvcNAQEMBQADggIBAHxIccK2wEWrdA/GP0ni/A/Wdf3N
UNHgS7Oz0aiZX/5dNQ1sC93QrWFgGIk44vC3NdK1IToMDliZOHzU190CTdTc9e6Q
43tnk6is1BtQu8VP5tPxtR7w/5m8IzOwyKimJ9bRW+1vFN5LBxoMUP0O377rT7KY
EMsiKuYd10unrhXRATYJC4ZDT07nxX5co2uDLkk+lIiZi1LTlj9xmCQvN4L6bHTy
vNsGIbu4UGdwJBW2CyKP97kn5AN8hJW3ZgSpklXCvRHHIQpyf2XAYKZQSen2I0gg
Oo6SJqgXjJivFKc9zkytwI6MPETxf/sT+RTXezM9EF5k5yc9DEzicddmzq73TrZk
ulQrt/0D15hnmDeyCmMg5bD72KSNOi5CIpoi9CZVgzAVx6JCs7/QNsU2UqdzZ3pz
blSsvOmJ2KXrH22sJ1DEyOvUHFQpTbu23qvXx/EfFGS6f0cxZe95fRTE8BnkgHbn
OygAm0RvJFf1B9yOWrQAWJdWsQv6CHVx3htTyO698KsiTL1rul2KRFk8JGuqvOl9
i19KTdeMVLCrdpuAKE1FdGUQYCH5jnlf2pL7F4QA28SuglmBPCd3nlb3B8i9vj2R
xZeK5pwPWRZYSGx9pBYy7RbJLaeW9eT9xc9lpN3XAOjJDvSdsqQCgMwb8CjrsDF3
NJ7DzNfImza7xSXi
-----END CERTIFICATE-----
''';

/// The CA family root, PEM (the cross-certificate the server sends; same key as the self-signed root).
const rootPem = '''
-----BEGIN CERTIFICATE-----
MIIFiTCCBHGgAwIBAgIQCwxrLEZpF7BHc8ZH1K/AyDANBgkqhkiG9w0BAQwFADBh
MQswCQYDVQQGEwJVUzEVMBMGA1UEChMMRGlnaUNlcnQgSW5jMRkwFwYDVQQLExB3
d3cuZGlnaWNlcnQuY29tMSAwHgYDVQQDExdEaWdpQ2VydCBHbG9iYWwgUm9vdCBH
MjAeFw0yNTA1MjEwMDAwMDBaFw0yOTA2MTkyMzU5NTlaMFExCzAJBgNVBAYTAlVT
MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xIjAgBgNVBAMTGU1pY3Jv
c29mdCBUTFMgUlNBIFJvb3QgRzIwggIiMA0GCSqGSIb3DQEBAQUAA4ICDwAwggIK
AoICAQDf6oufR+EoEHGvQdYZ25JX3mur5i7erTpgg7cTmKxbuTILe+ufcidrXUCr
vhgGk7IN0hLtuHT1fy/qqBeU9jMWV4reIHwh3bfarN5OZLBazUt18+8CZE3tUtqj
jwTokfjX+z8Z/U5FOV7oKcPW8mevswCUwY3h8EoYmDn6wAmEM0EFAwWr9HXhU6Uh
klxETOZgV6SQApfH1diTBDJK7YVR7dbFuqA/Noovb0w5qARpIoQ7dRT32T60qdAH
QTiBfkZIHegZ5nC4oKoY3XK/fn21bE4ZcBGEBBOB1GL9nGvxHN3/7Kfg5seNMUu/
8mszzNGMtv6xG6NKqF8OfzF2OD8HR2wBqKylFNqCsF8fbLyJGsASKst7lx8oLjEW
ilNMdWb5fQHWwmCqZY8xnnLLzJst5UQZk1erbo7C2S5lsHIt56HDoX5JHVln1gnU
GBJtwJVFeMnxYGrk9u4GJDtzSloRwj6XYcB47u8TpzDiSjgt7lgXEyC3NirfCzK0
wjixkd0SsEW2fMCxHWKhnd1xEhWWAZ0KCfWx3bPZ4DhCNPZptsOvFnP+1EP4Q+RY
+U+z8+zWPZQ6QDgVqwyG0GTOGmPohJRVCVq2BLbRPpoVx2QRgNAbgg5N/0WesmUH
JR/bmsjG7NZbhVAEnxzLXSCCZ5554t/o8uhvxCByMIblnXUnNQIDAQABo4IBSzCC
AUcwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4EFgQU3pGGSLehMVkx8UtfB6nciHna
qHYwHwYDVR0jBBgwFoAUTiJUIBiV5uNu5g/6+rkS7QYXjzkwDgYDVR0PAQH/BAQD
AgGGMBMGA1UdJQQMMAoGCCsGAQUFBwMBMHYGCCsGAQUFBwEBBGowaDAkBggrBgEF
BQcwAYYYaHR0cDovL29jc3AuZGlnaWNlcnQuY29tMEAGCCsGAQUFBzAChjRodHRw
Oi8vY2FjZXJ0cy5kaWdpY2VydC5jb20vRGlnaUNlcnRHbG9iYWxSb290RzIuY3J0
MEIGA1UdHwQ7MDkwN6A1oDOGMWh0dHA6Ly9jcmwzLmRpZ2ljZXJ0LmNvbS9EaWdp
Q2VydEdsb2JhbFJvb3RHMi5jcmwwEwYDVR0gBAwwCjAIBgZngQwBAgIwDQYJKoZI
hvcNAQEMBQADggEBAAu8tCs3dMVLpzYCNsav4RPMipqXG/zjRIzuVADl5EEaRvAL
djT/mVViNaqtipwMWmLMQ8DL6kodvWsdr7EZJWac93luWyWAJIGFx3ktNV9CCXjt
n+Jl1cQgUIIQj2o67RiOSImrpgn44YD8BnUWJyVaj7g6cGwYR/Bj9FMO2RU1IPOR
PRMBoOL6JAhFVnfRZ6kxQtBX/xomvsVD2FepY/+v8zrY9ntLEKKXoc9mvmdnCfm1
TOerGSu/Ij193sb372M4LN1WxPkJUtrf44hv1W1r9whBL44+hjGf8XxK9dZhpEZG
KO9XurBvktjSdyXte6YpzjtyeRHU4KdUbTUrpHo=
-----END CERTIFICATE-----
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

/// A TLS context that trusts only the pinned CAs. Each is loaded as its PEM: BoringSSL reads raw bytes as PEM or
/// PKCS12, never DER (DER fails every handshake with BAD_PKCS12_DATA).
SecurityContext pinnedContext() {
  final context = SecurityContext(withTrustedRoots: false);
  for (final pem in [intermediatePem, rootPem]) {
    final der = pemDer(pem);
    if (der != null && isPinned(der)) context.setTrustedCertificatesBytes(utf8.encode(pem));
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
