# Certificate pinning for the Sorarin server

The app talks to the deployed server over a TLS connection pinned to the CA family that issues its certificate. A
certificate from any other CA (an unrelated public CA, a corporate proxy root, a user-installed root) is refused
before any request body or session token is sent. Normal verification still runs: hostname, validity and signature.

## What is pinned

Pins are the base64 SHA-256 of a CA certificate's SubjectPublicKeyInfo (SPKI), not of the leaf: the leaf rotates every
few weeks and installed apps must keep working.

| Role | Certificate | SPKI pin | Not after |
|------|-------------|----------|-----------|
| Issuing intermediate | Microsoft TLS G2 RSA CA OCSP 04 | `Cgcdqp4tWwaW/5zVT0SzM3JVarwR9qZzaApjgFqeVic=` | 2029-06-03 |
| Backup (CA family root) | Microsoft TLS RSA Root G2 | `SwPJlmyGOywAipWl7ZJUBwRIx7IZ0oMQL2psW26OKs0=` | 2029-06-19 |

The CA certificates live in the repo as constants in `app/lib/core/network/pinning.dart`.

The client trusts only the CAs whose SPKI matches a pin in the code, so a PEM that does not match its pin is ignored
(fail closed) and a unit test fails.

## Scope

Only `https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io` is pinned. Plain HTTP, a local
`SORARIN_SERVER` and every third-party host (providers, maps, page reads) keep the platform trust store.

## Checking the live chain

```sh
openssl s_client -connect sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io:443 \
  -servername sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io -showcerts
```

The second certificate block is the issuing intermediate, the third the CA family root. Compute a pin with:

```sh
openssl x509 -in ca.pem -pubkey -noout -out ca.pub.pem
openssl pkey -pubin -in ca.pub.pem -outform DER -out ca.der
openssl dgst -sha256 -binary ca.der | base64
```

## Rotating the pins (before 2029-06-19)

1. Fetch the live chain with the command above.
2. Compute the SPKI pin of the new issuing intermediate and of the new CA family root.
3. Ship an app update that adds the new intermediate and root: append the pins to `pins` and the PEMs to
   `app/lib/core/network/pinning.dart`. Keep the old pins until the old certificates are out of use, then remove them.
4. Re-run the pin test: `flutter test test/core/pinning_test.dart`.

A rotation of the leaf alone needs nothing: it is signed by the same intermediate.

## Limits

- The pin is the CA family, not the leaf: the client trusts the two CA certificates, so any intermediate under the
  pinned root passes. That still defeats an unrelated CA and a local proxy root, which is the attack this protects
  against.
- A build that must talk to a different HTTPS server (staging) does not pin; only the deployed host is pinned.
