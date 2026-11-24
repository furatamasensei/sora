//! Link to the glasses: USB serial (`/dev/ttyACM0`) or WiFi (`wifi:192.168.1.20`, TCP). A reader thread
//! turns bytes into `Response`s; writes go straight out. Same framed protocol on both.
use protocol::{BAUD, Deframer, Request, Response, TCP_PORT};
use serialport::SerialPort;
use std::io::{ErrorKind, Read, Write};
use std::net::TcpStream;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::time::Duration;

pub enum Event {
    Msg(Response),
    /// A frame failed CRC/decoding (boot log noise, line errors).
    Corrupt,
    Closed(String),
}

enum Conn {
    Serial(Box<dyn SerialPort>),
    Tcp(TcpStream),
}

pub struct Link {
    conn: Conn,
    pub rx: Receiver<Event>,
    alive: Arc<AtomicBool>,
    reader: Option<std::thread::JoinHandle<()>>,
}

/// Port-list name for the WiFi link to the glasses at `ip`.
pub fn wifi_name(ip: std::net::Ipv4Addr) -> String {
    format!("wifi:{ip}")
}

impl Link {
    pub fn open(name: &str, notify: crate::Notify) -> Result<Self, String> {
        let (conn, reader): (Conn, Box<dyn Read + Send>) = match name.strip_prefix("wifi:") {
            Some(ip) => {
                let addr = format!("{ip}:{TCP_PORT}").parse().map_err(|e| format!("alamat {ip}: {e}"))?;
                let s = TcpStream::connect_timeout(&addr, Duration::from_secs(3)).map_err(|e| format!("WiFi {ip}: {e}"))?;
                let _ = s.set_nodelay(true);
                let _ = s.set_read_timeout(Some(Duration::from_millis(200)));
                let r = s.try_clone().map_err(|e| e.to_string())?;
                (Conn::Tcp(s), Box::new(r))
            }
            None => {
                let mut port = serialport::new(name, BAUD).timeout(Duration::from_millis(50)).open().map_err(|e| format!("buka {name}: {e}"))?;
                // Both lines released: the auto-reset circuit leaves EN and IO0 alone, so the app keeps running.
                // RTS first: dropping DTR while RTS is still asserted would pull EN low and reset the chip.
                let _ = port.write_request_to_send(false);
                let _ = port.write_data_terminal_ready(false);
                let r = port.try_clone().map_err(|e| e.to_string())?;
                (Conn::Serial(port), Box::new(r))
            }
        };
        let (tx, rx) = channel();
        let alive = Arc::new(AtomicBool::new(true));
        let alive2 = alive.clone();
        let mut reader = reader;
        let tcp = matches!(conn, Conn::Tcp(_));
        let reader = std::thread::spawn(move || {
            let mut buf = vec![0u8; 64 * 1024];
            let mut deframer = Deframer::default();
            while alive2.load(Ordering::Relaxed) {
                match reader.read(&mut buf) {
                    // TCP read of 0 = the glasses closed the connection; serial just had nothing yet.
                    Ok(0) if tcp => {
                        let _ = tx.send(Event::Closed("koneksi WiFi ditutup".into()));
                        notify();
                        break;
                    }
                    Ok(0) => {}
                    Ok(n) => {
                        deframer.push::<Response>(&buf[..n], |m| {
                            let _ = tx.send(m.map_or(Event::Corrupt, Event::Msg));
                        });
                        notify();
                    }
                    Err(e) if matches!(e.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock | ErrorKind::Interrupted) => {}
                    Err(e) => {
                        let _ = tx.send(Event::Closed(e.to_string()));
                        notify();
                        break;
                    }
                }
            }
        });
        Ok(Self { conn, rx, alive, reader: Some(reader) })
    }

    pub fn is_wifi(&self) -> bool {
        matches!(self.conn, Conn::Tcp(_))
    }

    pub fn send(&mut self, req: &Request) -> Result<(), String> {
        let buf = protocol::encode(req);
        // The serial port's 50 ms write timeout truncates any frame the OS does not drain in time (ack,
        // voiceprint); ~2 KB at 2 Mbaud takes ~10 ms, so write in chunks well under it.
        let w = match &mut self.conn {
            Conn::Serial(p) => p as &mut dyn Write,
            Conn::Tcp(s) => s,
        };
        for part in buf.chunks(2048) {
            w.write_all(part).map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    /// Pulse EN via RTS (same as esptool's hard reset) so the firmware restarts. USB only.
    pub fn hard_reset(&mut self) {
        if let Conn::Serial(p) = &mut self.conn {
            let _ = p.write_data_terminal_ready(false);
            let _ = p.write_request_to_send(true);
            std::thread::sleep(Duration::from_millis(100));
            let _ = p.write_request_to_send(false);
        }
    }
}

impl Drop for Link {
    fn drop(&mut self) {
        self.alive.store(false, Ordering::Relaxed);
        if let Conn::Tcp(s) = &self.conn {
            let _ = s.shutdown(std::net::Shutdown::Both);
        }
        // The reader holds a clone of the port; wait (≤ one 50 ms read timeout) so the port is really
        // closed when the link is, and a new link can open it right away.
        if let Some(h) = self.reader.take() {
            let _ = h.join();
        }
    }
}

pub fn list_ports() -> Vec<String> {
    let mut v: Vec<String> = serialport::available_ports()
        .map(|p| p.into_iter().map(|p| p.port_name).collect())
        .unwrap_or_default();
    // USB serial adapters first; skip the dozens of legacy /dev/ttyS*.
    v.retain(|p| !p.starts_with("/dev/ttyS"));
    v.sort();
    v
}

/// The first USB serial port: the board's ttyACM/ttyUSB on Linux, a COM port Windows reports as USB.
pub fn usb_port() -> Option<String> {
    let mut v: Vec<_> = serialport::available_ports().unwrap_or_default();
    v.sort_by(|a, b| a.port_name.cmp(&b.port_name));
    v.into_iter()
        .find(|p| p.port_name.contains("ttyACM") || p.port_name.contains("ttyUSB") || matches!(p.port_type, serialport::SerialPortType::UsbPort(_)))
        .map(|p| p.port_name)
}
