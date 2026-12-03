//! [`Http`] over `ureq` (rustls), for the apps on computers and phones.
use crate::Http;
use std::time::Duration;

#[derive(Clone)]
pub struct UreqHttp {
    /// Every other host: the platform's roots.
    open: ureq::Agent,
    /// The deployed server: only the pinned CAs may sign its chain, so a proxy's root cannot impersonate it.
    pinned: ureq::Agent,
}

impl UreqHttp {
    pub fn new() -> Self {
        Self { open: agent(None), pinned: agent(Some(pinned_tls())) }
    }

    fn agent(&self, url: &str) -> &ureq::Agent {
        if crate::pinning::is_pinned_host(url) { &self.pinned } else { &self.open }
    }

    fn request(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<ureq::http::Response<ureq::Body>, String> {
        // each method as itself: every write used to go out as POST (PUT /notes → 405, lists never synced)
        let with = |mut req: ureq::RequestBuilder<ureq::typestate::WithoutBody>| {
            for (k, v) in headers {
                req = req.header(*k, *v);
            }
            if body.is_empty() { req.call() } else { req.force_send_body().send(body) }
        };
        let with_body = |mut req: ureq::RequestBuilder<ureq::typestate::WithBody>| {
            for (k, v) in headers {
                req = req.header(*k, *v);
            }
            req.send(body)
        };
        let agent = self.agent(url);
        let r = match method {
            "GET" => with(agent.get(url)),
            "DELETE" => with(agent.delete(url)),
            "PUT" => with_body(agent.put(url)),
            "PATCH" => with_body(agent.patch(url)),
            _ => with_body(agent.post(url)),
        };
        r.map_err(|e| e.to_string())
    }
}

fn agent(tls: Option<ureq::tls::TlsConfig>) -> ureq::Agent {
    let mut config = ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(90)))
        .http_status_as_error(false);
    if let Some(tls) = tls {
        config = config.tls_config(tls);
    }
    config.build().into()
}

fn pinned_tls() -> ureq::tls::TlsConfig {
    let anchors: Vec<ureq::tls::Certificate<'static>> = crate::pinning::pinned_pems()
        .iter()
        .filter_map(|pem| ureq::tls::Certificate::from_pem(pem.as_bytes()).ok())
        .collect();
    ureq::tls::TlsConfig::builder()
        .root_certs(ureq::tls::RootCerts::Specific(std::sync::Arc::new(anchors)))
        .build()
}

impl Http for UreqHttp {
    fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
        let mut r = self.request(method, url, headers, body)?;
        let status = r.status().as_u16();
        let bytes = r.body_mut().with_config().limit(20 << 20).read_to_vec().map_err(|e| e.to_string())?;
        Ok((status, bytes))
    }

    fn stream_lines(&self, url: &str, headers: &[(&str, &str)], body: &[u8], line: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
        use std::io::BufRead;
        let mut r = self.request("POST", url, headers, body)?;
        let status = r.status().as_u16();
        for l in std::io::BufReader::new(r.body_mut().as_reader()).lines() {
            if !line(&l.map_err(|e| e.to_string())?) {
                break;
            }
        }
        Ok(status)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{BufRead, BufReader, Write};

    /// A one-request server that answers with the method it received.
    fn echo_method() -> String {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = l.local_addr().unwrap();
        std::thread::spawn(move || {
            for s in l.incoming().flatten() {
                let mut r = BufReader::new(s.try_clone().unwrap());
                let mut first = String::new();
                r.read_line(&mut first).unwrap();
                let method = first.split_whitespace().next().unwrap_or("").to_string();
                // read the headers and body too, so the client is not cut off mid-send
                let mut len = 0;
                loop {
                    let mut h = String::new();
                    if r.read_line(&mut h).unwrap_or(0) == 0 || h.trim().is_empty() {
                        break;
                    }
                    if let Some(v) = h.to_lowercase().strip_prefix("content-length:") {
                        len = v.trim().parse().unwrap_or(0);
                    }
                }
                std::io::Read::read_exact(&mut r, &mut vec![0; len]).unwrap();
                let mut s = s;
                write!(s, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{method}", method.len()).unwrap();
            }
        });
        format!("http://{addr}/x")
    }

    /// Seen: every write went out as POST, so `PUT /notes` got 405 and Sora's lists never reached the account.
    #[test]
    fn each_method_goes_out_as_itself() {
        let (http, url) = (UreqHttp::new(), echo_method());
        for m in ["GET", "POST", "PUT", "PATCH", "DELETE"] {
            let (status, body) = http.send(m, &url, &[], if m == "GET" || m == "DELETE" { b"" } else { b"{}" }).unwrap_or_else(|e| panic!("{m}: {e}"));
            assert_eq!((status, String::from_utf8(body).unwrap()), (200, m.to_string()));
        }
    }
}
