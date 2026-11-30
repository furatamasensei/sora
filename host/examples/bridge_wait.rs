//! Starts only the browser bridge and reports how long until the extension (re)connects.
fn main() {
    let t0 = std::time::Instant::now();
    sora_host::browser::start();
    while !sora_host::browser::connected() {
        if t0.elapsed().as_secs() > 120 {
            return println!("no connection within 120 s");
        }
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
    println!("extension connected after {:.1} s", t0.elapsed().as_secs_f32());
}
