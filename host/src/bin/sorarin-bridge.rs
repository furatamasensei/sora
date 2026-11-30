//! Native-messaging host for the Sorarin browser extension: the browser starts it and talks over stdin/stdout
//! (u32 little-endian length + JSON per message); it relays to the Sora hub's WebSocket (browser::PORT) and
//! keeps retrying while the hub is down. An open native port also keeps the extension's service worker alive,
//! which a WebSocket from the extension itself didn't: after 30 s without the hub it never reconnected.
use std::io::{Read, Write};
use std::sync::mpsc::{TryRecvError, channel};
use std::time::Duration;
use tungstenite::Message;

fn read_native(stdin: &mut impl Read) -> Option<String> {
    let mut len = [0u8; 4];
    stdin.read_exact(&mut len).ok()?;
    let mut buf = vec![0u8; u32::from_le_bytes(len) as usize];
    stdin.read_exact(&mut buf).ok()?;
    String::from_utf8(buf).ok()
}

fn write_native(out: &mut impl Write, msg: &str) -> std::io::Result<()> {
    out.write_all(&(msg.len() as u32).to_le_bytes())?;
    out.write_all(msg.as_bytes())?;
    out.flush()
}

fn main() {
    // the browser closes stdin when the extension disconnects: that ends us
    let (from_ext, ext_rx) = channel::<String>();
    std::thread::spawn(move || {
        let mut stdin = std::io::stdin();
        while let Some(m) = read_native(&mut stdin) {
            if from_ext.send(m).is_err() {
                break;
            }
        }
        std::process::exit(0);
    });
    let mut stdout = std::io::stdout();
    loop {
        let url = format!("ws://127.0.0.1:{}", sora_host::browser::PORT);
        let Ok((mut ws, _)) = tungstenite::connect(&url) else {
            std::thread::sleep(Duration::from_secs(1));
            continue;
        };
        if let tungstenite::stream::MaybeTlsStream::Plain(s) = ws.get_ref() {
            let _ = s.set_read_timeout(Some(Duration::from_millis(50)));
        }
        loop {
            match ws.read() {
                Ok(Message::Text(t)) => {
                    if write_native(&mut stdout, &t).is_err() {
                        return;
                    }
                }
                Ok(_) => {}
                Err(tungstenite::Error::Io(e)) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
                Err(_) => break, // hub gone: reconnect
            }
            match ext_rx.try_recv() {
                Ok(m) => {
                    if ws.send(Message::text(m)).is_err() {
                        break;
                    }
                }
                Err(TryRecvError::Empty) => {}
                Err(TryRecvError::Disconnected) => return,
            }
        }
    }
}
