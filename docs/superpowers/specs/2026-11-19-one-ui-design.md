# Satu UI untuk HP dan desktop

## Intent

Pemilik: "kode ui mobile dengan desktop jangan dipisah. buat responsive instead jadi kita gak kerja 2 kali!" dan
alur desktop "harusnya sama persis seperti mobile". Pemicunya: pairing di desktop dibuat sebagai jalan pintas
(menu langsung ke PairingPage tanpa login), berbeda dari HP. Tujuannya: satu kode UI, setiap fitur UI ditulis
sekali dan tampil di HP dan desktop.

## Aturan utama: satu codebase UI, tanpa duplikasi

Pemilik: "tolong benar benar pakai 1 codebase UI ya, bukan copy paste. gw gak mau ada code duplication".
Setiap halaman, widget, dan alur ada di **satu** tempat. Kode Bluetooth ke kacamata juga satu (lihat "Link ke
kacamata"). Yang boleh berbeda per platform hanya: izin Android, foreground service, tool HP, chrome jendela
desktop (title bar, island), dan otak Rust yang dipakai. Review akhir memeriksa duplikasi secara eksplisit.

## Goals

- Satu alur di kedua platform: login Google → onboarding (pertama kali) → home. Drawer, Kacamata (daftar +
  pasangkan), Pengaturan, Profil, dan onboarding adalah widget yang sama.
- Layout responsif menurut lebar, bukan menurut platform (desktop yang jendelanya sempit tampil seperti HP).
- Yang beda hanya "mesin" di belakang UI: HP = hub Rust di HP; desktop = hub Rust di laptop. Keduanya memakai
  mic, speaker, dan kamera perangkatnya sendiri, setelah dicek ada (lihat "Kemampuan perangkat").
- Desktop tersambung ke kacamata lewat Bluetooth bila komputernya punya Bluetooth, fallback ke USB bila tidak
  (pemilik).

## Non-goals

- Mengubah otak desktop: hub laptop tetap memakai kunci provider dari `~/esp32-checker/.env`, bukan token sesi
  (keputusan builder; login di desktop dipakai untuk akun: kacamata, galeri nanti).
- Menyatukan dua otak Rust (`native/hub/src/phone.rs` dan `host/`); yang disatukan di proyek ini UI, Bluetooth,
  dan pengecekan kemampuan.
- iOS, web.

## Anti-goals

- Dua salinan widget yang sama dengan nama beda (itu yang sedang dihapus).
- `if (Platform.isAndroid)` tersebar di widget: perbedaan platform hanya di mesin dan di daftar langkah/menu
  yang diberikan mesin.

## Approaches

1. **Satu shell + mesin per platform (dipilih pemilik).** Widget bersama membaca model view bersama dan
   memanggil perintah bersama; dua implementasi mesin menerjemahkan ke `PhoneView/PhoneCommand` dan
   `UiView/UiCommand`.
2. Satu sinyal Rust untuk kedua platform (gabung `PhoneView` dan `UiView` di Rust). Lebih bersih di Dart, tapi
   merombak hub Rust dua platform sekaligus; ditolak karena biaya dan risiko.
3. Tetap dua file, ekstrak widget bersama sedikit demi sedikit. Tetap kerja dua kali untuk alur; ditolak.

## Design

### Mesin (`lib/engine.dart`)

`abstract class Engine extends ChangeNotifier` dengan:

- view bersama `SoraView` (Dart murni): `listen`, `heard`, `heardId`, `speakLevel`, `micLevel`, `micSpeaking`,
  `micVoice` (HP: 1 bila tidak ada), `enrollStep/Total/Line`, `aiMissing` (+ teks petunjuk), `activity`, `reply`,
  `voice`, `wake`, `providers`, `hasTts`, `speak`, `log`, `notice`.
- status perangkat untuk ikon bawah: HP / Komputer / Kacamata (on, detail).
- perintah: `startEnroll`, `forgetVoice`, `setThreshold`, `setSpeak`, `play(Uint8List pcm)` (klip onboarding),
  `clearNotice`, `session(String token)` (HP meneruskan ke Rust; desktop tidak memakai).
- `PairFeed get pairFeed` (sudah ada: Bridge di HP, USB di desktop).
- `List<String> setupSteps` untuk onboarding (HP: izin yang belum diberikan; desktop: kosong), `grant(name)`,
  `start()`.
- `List<Widget> extraSettings(BuildContext)` dan `List<DrawerItem> extraMenu`: HP = menu Izin; desktop = bagian
  Pengaturan port/reset/kamera, WiFi kacamata, Bluetooth kacamata, muat ulang .env, biaya.

`PhoneEngine` (`lib/engine_phone.dart`): isi `_PhoneHomeState` sekarang yang bukan UI: izin, foreground
service, Bridge, GPS, tool HP, voice check. `DesktopEngine` (`lib/engine_desktop.dart`): langganan `UiView`,
`PhotoBlob`, `ScanBlob`, perintah `UiCommand*`, dan `Bridge` bila Bluetooth tersedia.

### UI bersama

- `lib/home.dart`: boot (login → onboarding → home), home (orb, transcript, glow, drawer, avatar, tema, ikon
  perangkat, notice), halaman rekam suara wajib. Pindahan dari `phone.dart`, digeneralisasi ke `Engine`.
- `lib/onboarding.dart`, `lib/settings.dart` (bagian bersama + `extraSettings`), login & profil: pindahan dari
  `phone.dart`.
- `lib/glasses.dart`: tetap; `GlassesPage` dari drawer di kedua platform. Jalan pintas `keepOpen` dihapus.
- Responsif: `LayoutBuilder`; lebar ≥ 720 dp → halaman Pengaturan/Kacamata/pairing dibatasi lebar konten
  (`ConstrainedBox(maxWidth: 640)`) dan pairing menaruh QR dan preview berdampingan; di bawahnya tata letak HP.
- Desktop tetap punya chrome jendela: title bar dan island dipasang di `MaterialApp.builder` (sudah di sana
  untuk frame), bukan di tiap halaman. `desktop.dart` menyisakan island + title bar saja.

### Link ke kacamata

Pemilik: desktop lewat Bluetooth = "sama seperti HP (pairing dan pendamping saja)"; mic dan kamera penuh tidak
perlu lewat kacamata karena laptop punya mic dan webcam sendiri. Pemilik juga: "make sure linux tetap supported.
jangan drop fitur tanpa persetujuan gw". Jadi mic/webcam laptop **ditambahkan**; tidak ada fitur yang hilang:
mic kacamata lewat USB/WiFi, foto kamera kacamata, link WiFi tanpa kabel, presence (siapa otaknya), dan alat
pengembang di Pengaturan (port, reset, WiFi/Bluetooth kacamata, log) tetap ada.

- `Bridge` (bridge.dart) pindah dari `flutter_reactive_ble` (Android/iOS saja) ke `universal_ble` 3.3.0
  (pub.dev: Android, iOS, macOS, Windows, **Linux** lewat BlueZ, Web): HP dan desktop memakai **kode Bluetooth yang sama** (pairing: preview + status; tool;
  lokasi) lewat protokol JSON-baris yang sudah ada (firmware/src/phone.rs). Tanpa perubahan firmware.
- Desktop: Bluetooth ada dan menyala → `Bridge`; tidak ada → USB sebagai fallback untuk hal yang sama (pairing
  preview + status lewat `Scan`/`PairStatus`, sudah dibuat).
- Kacamata melayani satu pendamping Bluetooth sekaligus. Komputer tidak meminjamkan apa pun lewat Bluetooth
  (tanpa tool, tanpa cek suara), jadi ia memakai slot itu hanya selama halaman pairing terbuka dan tidak
  merebutnya dari HP di luar itu (temuan review akhir).

### Kemampuan perangkat (framework universal)

Pemilik: "jangan berasumsi mic dan kamera built in di laptop pasti ada … user kita akan ada ribuan orang dengan
jenis laptop, brand, dan spesifikasi yang berbeda. tugas lo adalah bikin framework universal untuk handle ini
semua". Jadi tidak ada fitur yang menganggap perangkat keras ada; semuanya dicek dulu.

- Satu model di Dart, `Capability`: `mic`, `speaker`, `camera`, `bluetooth`, `location`, ditambah yang khusus
  Android (notifikasi, kontak, telepon, kalender, overlay). Tiap kemampuan punya satu status:
  `absent` (perangkat kerasnya tidak ada), `off` (ada tapi mati, misal Bluetooth dimatikan), `needsPermission`,
  `denied`, `ready`; plus alasan untuk ditampilkan.
- Satu `Capabilities` service (ChangeNotifier) yang mengecek saat mulai dan saat berubah (app kembali ke depan,
  perangkat dicolok/dicabut lewat poll ringan). Sumber pengecekan per platform, satu antarmuka:
  - Android: `permission_handler` + status adapter `universal_ble` (seperti sekarang, dipindah ke sini).
  - Desktop: hub Rust melaporkan perangkat audio masuk/keluar dan kamera yang ada (enumerasi, bukan nama
    perangkat tertentu); Bluetooth dari `universal_ble`. Izin OS (macOS mic/kamera) masuk `needsPermission`.
- Halaman Izin menjadi halaman **Perangkat & izin** yang sama di semua platform: tiap kemampuan, statusnya,
  alasannya, dan tombol yang cocok (Izinkan / Buka pengaturan / "tidak ada di perangkat ini"). Onboarding
  menampilkan langkah untuk kemampuan yang `needsPermission`; yang `absent` tidak ditanyakan.
- Fitur membaca `Capabilities` sebelum jalan: tanpa mic → Sora tidak mendengar dan home bilang kenapa (chat
  teks tetap); tanpa kamera → tool kamera tidak ditawarkan ke agen; tanpa speaker → balasan hanya teks; tanpa
  Bluetooth → USB untuk pairing, atau pesan bila USB juga tidak ada.
- Audio desktop pindah dari `arecord`/`aplay` (hanya Linux ALSA) ke `cpal` (Linux, Windows, macOS; enumerasi
  perangkat), dengan perilaku yang sama di Linux. Webcam desktop lewat `nokhwa` (lintas platform) sebagai sumber
  foto **tambahan**: saat kacamata tersambung, foto tetap dari kamera kacamata seperti sekarang; webcam dipakai
  saat kacamata tidak ada.

### Rust

- Desktop memutar klip onboarding: sinyal Dart→Rust `UiPlay` (binary PCM 24 kHz mono, kosong = berhenti),
  diputar lewat speaker laptop (bila ada).
- Hub desktop: `cpal` untuk mic/speaker, `nokhwa` untuk webcam, laporan kemampuan ke Dart; link USB ke kacamata
  tetap ada untuk fallback pairing dan alat pengembang (Pengaturan).

### Login desktop

`signInWithGoogle()` di desktop = browser + loopback 127.0.0.1 + PKCE dengan client "Desktop app"
(`app/.env`, `--dart-define-from-file=.env`; client id sudah ada di `GOOGLE_CLIENT_IDS` server). Sudah ditulis
di `session.dart`. Token disimpan `flutter_secure_storage` (libsecret di Linux).

## Done

- Tidak ada fitur yang ada sekarang hilang, di Android maupun Linux (daftar di "Link ke kacamata"); dicek
  satu per satu di review akhir.

- Dari install bersih di Linux desktop dan Android: login → onboarding → home; drawer Kacamata → daftar →
  Pasangkan → QR + preview kamera kacamata (Bluetooth bila ada, USB bila tidak).
- Laptop tanpa mic / tanpa webcam / tanpa Bluetooth (disimulasikan dengan mematikan perangkatnya): app tetap
  jalan, halaman Perangkat & izin menunjukkan statusnya, fitur yang butuh perangkat itu tidak ditawarkan.
- `phone.dart` dan `desktop.dart` tidak lagi berisi halaman yang ada di kedua platform.
- `dart analyze` bersih; tes widget yang ada tetap lulus.

## Keputusan builder

- Otak desktop tetap `.env` (non-goal di atas).
- Ambang responsif 720 dp.
- Klip onboarding di desktop diputar di speaker laptop.
- Foto di desktop (pemilik setuju): kamera kacamata bila tersambung, webcam bila tidak (keduanya dicek ada dulu).
  Pengecualian: pengguna menyebut webcam secara eksplisit ("lihat aku", "pakai webcam") → webcam. Agen memilih
  lewat argumen `sumber` di tool kamera (`kacamata` | `webcam`, default `kacamata`), hanya ditawarkan bila
  kedua kamera ada.
- Pengecekan perangkat desktop di Rust (cpal/nokhwa), bukan plugin Flutter per OS.
- Proyek ini besar; dikerjakan bertahap: (1) satu UI + Engine, (2) Bluetooth satu kode, (3) kemampuan
  perangkat + cpal/nokhwa.
