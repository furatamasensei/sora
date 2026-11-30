# Sora: ESP32-S3 voice assistant

Rust firmware + native desktop app (Rust + egui) turning a Freenove-style ESP32-S3 N16R8 CAM board
(OV3660, SD slot) with an INMP441 mic into a voice assistant. The PC does speech-to-text, the LLM and
speech; the board is ears, eyes and storage. WiFi and BLE are kept for upcoming device-to-device links
(WiFi starts on first use to save ~40 KB of internal RAM).

- `core/`     – **sora-core**: the assistant's brain (agent + tools, prompts, wake word, VAD, STT/TTS via
  provider adapters), compiled for both the firmware and the apps. Platform bits come in via the `Http` and
  `Host` traits. Headless check against real providers: `cargo run -p sora-core --example ask -- "…"`
- `companion/` – Android app (Flutter) that lends the glasses the phone's abilities over Bluetooth:
  read/reply messages (notification access), calls, calendar (native CalendarContract), music
  (YouTube Music + media keys), Google Maps navigation, GPS. Build: `flutter build apk` (toolchain in
  ~/.local/opt, Android SDK in ~/Android/Sdk). BLE via flutter_reactive_ble (BSD; flutter_blue_plus 2.x
  needs a paid license for commercial use). Bridge test without a phone: `--example fake_phone`.
## Reset to a new-user state

Before testing sign-in, pairing, or onboarding from scratch, follow `docs/reset-state.md` (Android, desktop,
board NVS, and the account's server settings). Do not re-derive the commands.

- `protocol/` – shared wire format (postcard + CRC16 + COBS over UART0 @ 2 Mbaud)
- `desktop/`  – app (tabs Asisten, WiFi, Bluetooth). Run: `esp32-checker` (installed in ~/.local/bin) or `cargo run --release -p desktop`
- `firmware/` – esp-idf-svc firmware (ESP-IDF v5.5.5 in `firmware/.embuild`). Flash: `firmware/flash.sh [port]`

Voice assistant (tab "Asisten"): INMP441 mic on I2S (SCK 41, WS 42, SD 14, L/R→GND), BOOT button = wake without the wake word.
Speech-to-text (Groq or local Whisper small) → chat model (OpenRouter / OpenCode Go, picked by prefix in
`.env`) with tools `lihat_kamera`, `ambil_foto`, `cari_tempat` (OpenStreetMap), `cari_web` (Tavily), spoken
replies via an audio-output model (`TTS_PROVIDER`). Config in `.env` at the repo root;
the tab stays disabled until every variable is filled. Always listening: say `WAKE_WORD`, the command is
submitted after a 0.8 s pause. Voice match: "Daftarkan suara saya" records 5 takes into
`~/esp32-checker/voiceprint.json` (WeSpeaker ResNet34, embedded from `desktop/models/`); other voices are
then ignored. Similarity check: `--example voice -- a.wav b.wav …`.
Assistant camera sleeps (OV3660 standby) and wakes on speech; while awake it runs at UXGA, the board
keeps ~3 s of frames in PSRAM and sends nothing until asked. The frame from the moment you stop
talking is pinned (`CamMark`) and sent only if a tool asks: `lihat_kamera` (look) or `ambil_foto`
(also saved to the SD card as `/DCIM/IMG_<time>.jpg`). Pipeline check: `--example cmd -- /dev/ttyACM0 photo`. Mic test: `cargo run --example mic`, STT test: `--example stt`.

Standalone mode: with no app talking to the board for 5 s, the glasses run Sora themselves (WiFi →
Groq STT / OpenRouter / Tavily directly, replies on the I2S speaker: MAX98357A BCLK 21, LRC 47, DIN 2).
Send the settings once from the Asisten tab ("Kirim pengaturan ke kacamata": `.env` incl. `WIFI_SSID`,
`WIFI_PASSWORD`, `TZ_OFFSET`); they're kept in NVS. Watch it without disturbing it: `--example cmd -- /dev/ttyACM0 listen 60`.
Presence: the glasses always send a BLE beacon ("Sora", manufacturer data `Y`, counter, IPv4). The app
is the brain only while it hears it at ≥ `PRESENCE_RSSI` dBm (default -85, 6 dB hysteresis, lost after 8 s);
out of range it goes passive (sends nothing) and the glasses take over ~5 s later. Without a cable the app
connects over WiFi (TCP port 7070) to the IP from the beacon. Checks: `--example presence`, `--example wifi_link -- <ip>`.
CLI checks: `--example cmd -- /dev/ttyACM0 <info|photo|wifi-scan|ble-scan|adv-on|adv-off>`.

## Board quirks
- Flash chip XM25QH128A (RDID 0x207018): stock ESP-IDF bootloaders (5.5 and 6.1) boot-loop on it.
  `firmware/bootloader/bootloader-xmc-patched.bin` accepts it; always flash with it (flash.sh does).
- `CONFIG_SCCB_HARDWARE_I2C_DRIVER_LEGACY=y` is required: esp-idf-hal links the legacy I2C driver
  and IDF aborts at boot if the camera uses the new one too.
- Factory firmware backup: `~/esp32-backup/factory-16MB.bin` (restore with `esptool write-flash 0 <file>`).
