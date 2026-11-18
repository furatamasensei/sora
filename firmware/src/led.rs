//! White status LED (WS2812 on GPIO48): off, dim steady (paired) or a bright aircraft-strobe double flash
//! (waiting to be paired).
use esp_idf_svc::hal::gpio::OutputPin;
use esp_idf_svc::hal::rmt::config::{MemoryAccess, TxChannelConfig};
use esp_idf_svc::hal::rmt::encoder::simple_encoder::{EncoderCallback, NotEnoughSpace, SimpleEncoder, SymbolBuffer};
use esp_idf_svc::hal::rmt::{PinState, Symbol, TxChannelDriver};
use esp_idf_svc::hal::units::Hertz;
use std::sync::atomic::{AtomicU8, Ordering};
use std::time::Duration;

#[derive(Clone, Copy, PartialEq)]
pub enum Led {
    Off = 0,
    On = 1,
    Pairing = 2,
}

static STATE: AtomicU8 = AtomicU8::new(Led::Off as u8);
const RES: Hertz = Hertz(10_000_000); // 1 tick = 0.1 us
const DIM: [u8; 3] = [8, 8, 8]; // GRB
const BRIGHT: [u8; 3] = [255, 255, 255];
/// Pairing: (lit, ms) steps of the double flash.
const STROBE: [(bool, u64); 4] = [(true, 80), (false, 120), (true, 80), (false, 1000)];

pub fn set(state: Led) {
    STATE.store(state as u8, Ordering::Relaxed);
}

struct Pixel;

impl EncoderCallback for Pixel {
    type Item = [u8; 3];

    fn encode(&mut self, input: &[[u8; 3]], buf: &mut SymbolBuffer<'_>) -> Result<(), NotEnoughSpace> {
        let ns = Duration::from_nanos;
        let bit = |one: bool| {
            let (h, l) = if one { (700, 600) } else { (350, 800) };
            Symbol::new_with(RES, PinState::High, ns(h), PinState::Low, ns(l)).unwrap()
        };
        let reset = Symbol::new_half_split(RES, PinState::Low, PinState::Low, Duration::from_micros(281)).unwrap();
        let mut syms = Vec::with_capacity(25);
        for byte in input[0] {
            syms.extend((0..8).map(|i| bit(byte & (0x80 >> i) != 0)));
        }
        syms.push(reset); // latches the pixel
        buf.write_all(&syms)
    }
}

pub fn spawn(log: crate::Tx, pin: impl OutputPin + 'static) -> anyhow::Result<()> {
    let mut tx = TxChannelDriver::new(
        pin,
        &TxChannelConfig {
            memory_access: MemoryAccess::Indirect { memory_block_symbols: 64 },
            resolution: RES,
            ..Default::default()
        },
    )?;
    std::thread::Builder::new().stack_size(3 * 1024).spawn(move || {
        // Not Send, so built here.
        let mut enc = match SimpleEncoder::with_config(Pixel, &Default::default()) {
            Ok(e) => e,
            Err(e) => return crate::send(&log, &protocol::Response::Log(format!("LED gagal init: {e}"))),
        };
        let (mut step, mut last) = (0, None);
        loop {
            let (color, ms) = match STATE.load(Ordering::Relaxed) {
                1 => (DIM, 100),
                2 => {
                    let (lit, ms) = STROBE[step];
                    step = (step + 1) % STROBE.len();
                    (if lit { BRIGHT } else { [0; 3] }, ms)
                }
                _ => ([0; 3], 100),
            };
            if last != Some(color) {
                // A failed frame leaves `last` unchanged so it is retried.
                if tx.send_and_wait(&mut enc, &[color], &Default::default()).is_ok() {
                    last = Some(color);
                }
            }
            std::thread::sleep(Duration::from_millis(ms));
        }
    })?;
    Ok(())
}
