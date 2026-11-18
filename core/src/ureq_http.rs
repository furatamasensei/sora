//! [`Http`] over `ureq` (rustls), for the apps on computers and phones.
use crate::Http;
use std::time::Duration;

#[derive(Clone)]
pub struct UreqHttp(ureq::Agent);

impl UreqHttp {
    pub fn new() -> Self {
        Self(ureq::Agent::config_builder().timeout_global(Some(Duration::from_secs(90))).http_status_as_error(false).build().into())
    }

    fn request(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<ureq::http::Response<ureq::Body>, String> {
        let r = if method == "GET" {
            let mut req = self.0.get(url);
            for (k, v) in headers {
                req = req.header(*k, *v);
            }
            req.call()
        } else {
            let mut req = self.0.post(url);
            for (k, v) in headers {
                req = req.header(*k, *v);
            }
            req.send(body)
        };
        r.map_err(|e| e.to_string())
    }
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
