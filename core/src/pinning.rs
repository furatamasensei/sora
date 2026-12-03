//! Certificate pinning for the deployed Sorarin server.
//!
//! Trust is pinned to the Microsoft TLS G2 CA family the server's chain is issued under, never to a leaf: the leaf
//! rotates every few weeks and the app must survive that. Two SPKIs are pinned: the interim that issues the current
//! leaf and the family root as the backup that survives an interim rotation. The pinned CAs are the only trust
//! anchors the Sorarin host gets, so an unrelated public CA or a proxy's root cannot impersonate the server; the
//! normal webpki checks (hostname, dates, signature) still run on top. See `docs/cert-pinning.md` to rotate.

use base64::Engine as _;
use sha2::{Digest as _, Sha256};

/// SPKI (base64 SHA-256) of the interim that issues the deployed server's leaf: Microsoft TLS G2 RSA CA OCSP 04.
pub const INTERMEDIATE_PIN: &str = "Cgcdqp4tWwaW/5zVT0SzM3JVarwR9qZzaApjgFqeVic=";

/// SPKI (base64 SHA-256) of the CA family root, the backup that keeps a rotation of the interim working: Microsoft
/// TLS RSA Root G2. Its cross-certificate expires 2029-06-19; a new pin must ship before then.
pub const ROOT_PIN: &str = "SwPJlmyGOywAipWl7ZJUBwRIx7IZ0oMQL2psW26OKs0=";

/// The interim CA, PEM.
pub const INTERMEDIATE_PEM: &str = include_str!("pins/microsoft-tls-g2-rsa-ca-ocsp-04.pem");
/// The CA family root, PEM (the cross-certificate the server sends; same key as the self-signed root).
pub const ROOT_PEM: &str = include_str!("pins/microsoft-tls-rsa-root-g2.pem");

/// Every documented pin.
pub const PINS: [&str; 2] = [INTERMEDIATE_PIN, ROOT_PIN];

/// Base64 SHA-256 of a certificate's SubjectPublicKeyInfo, the value a pin is.
pub fn spki_pin(cert_der: &[u8]) -> Option<String> {
    Some(base64::engine::general_purpose::STANDARD.encode(Sha256::digest(spki(cert_der)?)))
}

/// The DER of a certificate's SubjectPublicKeyInfo: what is hashed for a pin.
pub fn spki(cert_der: &[u8]) -> Option<&[u8]> {
    let cert = der(cert_der, 0)?;
    if cert.tag != 0x30 || cert.end != cert_der.len() {
        return None;
    }
    // tbsCertificate: version [0] (optional), serial, signature, issuer, validity, subject, subjectPublicKeyInfo
    let tbs = der(cert_der, cert.content)?;
    if tbs.tag != 0x30 {
        return None;
    }
    let mut at = tbs.content;
    if der(cert_der, at)?.tag == 0xa0 {
        at = der(cert_der, at)?.end;
    }
    for _ in 0..4 {
        at = der(cert_der, at)?.end;
    }
    let subject = der(cert_der, at)?;
    let key = der(cert_der, subject.end)?;
    (key.tag == 0x30).then(|| &cert_der[key.start..key.end])
}

/// Whether a certificate is one of the pinned CAs.
pub fn is_pinned(cert_der: &[u8]) -> bool {
    spki_pin(cert_der).is_some_and(|pin| PINS.contains(&pin.as_str()))
}

/// The embedded CAs, PEM, whose SPKI matches a documented pin. A mistyped or rotated certificate is dropped instead
/// of silently trusted.
pub fn pinned_pems() -> Vec<&'static str> {
    [INTERMEDIATE_PEM, ROOT_PEM]
        .into_iter()
        .filter(|pem| pem_der(pem).is_some_and(|der| is_pinned(&der)))
        .collect()
}

/// The trust anchors for the pinned host: DER of every pinned CA.
pub fn anchors() -> Vec<Vec<u8>> {
    pinned_pems().iter().filter_map(|pem| pem_der(pem)).collect()
}

/// Whether this request URL goes to the deployed server, the only host that is pinned. Plain HTTP, a local dev
/// server and every other host keep the platform roots.
pub fn is_pinned_host(url: &str) -> bool {
    let Some(rest) = url.strip_prefix("https://") else {
        return false;
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let authority = authority.rsplit('@').next().unwrap_or(authority);
    let host = authority.split(':').next().unwrap_or(authority);
    let deployed = crate::pairing::DEPLOYED.strip_prefix("https://").unwrap_or(crate::pairing::DEPLOYED);
    host.eq_ignore_ascii_case(deployed)
}

/// The DER inside a one-certificate PEM.
fn pem_der(pem: &str) -> Option<Vec<u8>> {
    let body: String = pem
        .lines()
        .filter(|line| !line.starts_with("-----"))
        .collect::<Vec<_>>()
        .concat();
    base64::engine::general_purpose::STANDARD.decode(body).ok()
}

struct Der {
    tag: u8,
    start: usize,
    content: usize,
    end: usize,
}

/// One DER TLV at `at`; rejects lengths that run past the input.
fn der(input: &[u8], at: usize) -> Option<Der> {
    let tag = *input.get(at)?;
    let first = *input.get(at + 1)?;
    let (len, header) = if first < 0x80 {
        (first as usize, 2)
    } else {
        let n = (first & 0x7f) as usize;
        if n == 0 || n > 4 {
            return None;
        }
        let mut len = 0usize;
        for i in 0..n {
            len = (len << 8) | *input.get(at + 2 + i)? as usize;
        }
        (len, 2 + n)
    };
    let content = at.checked_add(header)?;
    let end = content.checked_add(len)?;
    (end <= input.len()).then_some(Der { tag, start: at, content, end })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Seen: a pin file that no longer matches its documented hash would silently stop pinning anything.
    #[test]
    fn both_embedded_cas_match_their_pins() {
        let intermediate = pem_der(INTERMEDIATE_PEM).expect("the interim PEM decodes");
        let root = pem_der(ROOT_PEM).expect("the root PEM decodes");
        assert_eq!(spki_pin(&intermediate).as_deref(), Some(INTERMEDIATE_PIN));
        assert_eq!(spki_pin(&root).as_deref(), Some(ROOT_PIN));
    }

    #[test]
    fn the_anchors_are_exactly_the_pinned_cas() {
        let anchors = anchors();
        assert_eq!(anchors.len(), 2, "both pinned CAs are trusted");
        assert!(anchors.iter().all(|der| is_pinned(der)));
    }

    /// Seen: a certificate from any other CA must not be accepted just because it parses.
    #[test]
    fn a_foreign_certificate_is_not_pinned() {
        let mut foreign = pem_der(INTERMEDIATE_PEM).unwrap();
        // another key: flip the SPKI's last byte (inside the public key), which leaves the DER parseable
        let spki_end = {
            let key = spki(&foreign).unwrap();
            key.as_ptr() as usize - foreign.as_ptr() as usize + key.len()
        };
        foreign[spki_end - 1] ^= 0xff;
        assert!(spki(&foreign).is_some(), "still a certificate");
        assert!(!is_pinned(&foreign));
        // the signature is outside the SPKI: a re-signed copy of a pinned CA's key is still that key
        let mut resigned = pem_der(INTERMEDIATE_PEM).unwrap();
        *resigned.last_mut().unwrap() ^= 0xff;
        assert!(is_pinned(&resigned));
        assert!(spki_pin(b"not a certificate").is_none());
    }

    #[test]
    fn only_the_deployed_https_host_is_pinned() {
        assert!(is_pinned_host(crate::pairing::DEPLOYED));
        assert!(is_pinned_host(&format!("{}/notes?x=1", crate::pairing::DEPLOYED)));
        assert!(!is_pinned_host("http://127.0.0.1:8080/v1/openrouter/chat/completions"));
        assert!(!is_pinned_host("http://localhost:8080"));
        assert!(!is_pinned_host("https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io.evil.example"));
        assert!(!is_pinned_host("https://example.com"));
    }
}
