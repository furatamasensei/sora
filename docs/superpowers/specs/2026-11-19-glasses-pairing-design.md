# Pairing & aktivasi kacamata lewat QR (proyek B)

## Tujuan
Kacamata adalah tambahan opsional untuk akun Sorarin. Kacamata baru bisa dipakai setelah dipasangkan ke akun
lewat HP. Kalau kacamata diwariskan, pemilik lama cukup unpair, lalu pemilik baru memasangkannya ke HP-nya
sendiri. Proyek ini dikerjakan sebelum Galeri (`2026-11-19-gallery-design.md`), karena foto dari kacamata masuk
ke akun pemilik kacamata.

## Batas
- Non-goal: 4G/SIM, banyak akun untuk satu kacamata, transfer langsung tanpa unpair, OTA firmware.
- Anti-goal: kacamata yang belum dipasangkan bisa memakai AI; pemilik lama masih bisa memakai AI di kacamata
  yang sudah di-unpair; password WiFi pengguna sampai ke server.

## Alur
1. **Belum dipasangkan** (baru, atau sesudah unpair): LED putih berkedip ganda (strobo pesawat), kamera memindai QR.
   Kacamata tidak menjalankan asisten sama sekali, dan **mode laptop juga diblokir**: mic, kamera,
   `SetConfig` dan `WifiConnect` dari host ditolak. Host hanya mendapat status "belum dipasangkan". Alur
   `send_config` (`.env` ke kacamata) dihapus. Flash lewat USB tetap bisa, karena itu jalur bootloader.
   Selama login desktop (proyek A) belum ada, AI desktop dengan kacamata yang sudah dipasangkan masih memakai
   `.env` di laptop.
2. **HP: halaman "Pasangkan kacamata"** (perlu login). HP menampilkan nama WiFi yang sedang dipakai, lalu
   pengguna mengetik password-nya. Aplikasi meminta **kode pairing sekali pakai** ke server
   (`POST /devices/pair-code`, berlaku 10 menit), lalu menampilkan QR berisi `{ssid, password, code}`.
3. **Kacamata memindai QR**, tersambung ke WiFi itu, lalu mengirim `POST /devices/claim {code, device_id}`
   (`device_id` = MAC ESP32). Server mencatat kacamata itu milik akun yang meminta kode, lalu membalas dengan
   **token kacamata**.
4. Kacamata menyimpan WiFi + token di NVS. LED berganti jadi putih redup menyala terus, Sora menyapa
   ("Kacamata sudah tersambung"). HP melihat statusnya berubah jadi "tersambung" (polling
   `GET /devices`).
5. **Unpair** dari halaman "Kacamata" di HP: `DELETE /devices/{id}`. Begitu kacamata online lagi, server
   menolak tokennya (`401`), lalu kacamata menghapus token + WiFi dan kembali ke langkah 1.

## Server
- Token kacamata: JWT HS256 dengan `sid = device_id` dan `sub` pemilik, tanpa kedaluwarsa. Keabsahannya
  dicek dari catatan pairing di setiap panggilan, jadi unpair langsung berlaku.
- **Catatan pairing tanpa database**: objek R2 `devices/<device_id>.json` berisi `{owner_sub, paired_at}`.
  Kode pairing disimpan di `pair-codes/<code>.json`. R2 menjadi bagian dari proyek ini, dan bucket yang sama
  nanti dipakai Galeri.
- Middleware menerima token sesi (HP/desktop) **dan** token kacamata. Untuk token kacamata, `sub` diambil
  dari catatan pairing; kalau catatannya tidak ada atau `device_id`-nya beda, balasannya `401`.
- `POST /devices/claim` hanya menerima kode yang masih berlaku dan belum dipakai. Kode langsung dihapus setelah
  dipakai, dan kacamata yang masih dipasangkan ke akun lain ditolak.

## Kacamata (firmware)
- Pemindai QR dari frame kamera grayscale (pilihan saya: crate `rqrr`, Rust murni).
- Kunci provider tidak lagi dari `.env` (`send_config`). `<P>_BASE_URL` menunjuk ke server Sorarin, dan
  `<P>_API_KEY` diisi token kacamata, sama seperti di HP. `core` tidak perlu diubah.
- LED WS2812 di GPIO48 (sudah diuji menyala, 2026-11-19), selalu putih: mati = off, redup menyala terus =
  on dan sudah dipasangkan, kedip ganda ala strobo pesawat = pairing (terang 80 ms nyala, 120 ms mati, 80 ms
  nyala, 1000 ms mati, berulang).

## Aplikasi
- Onboarding HP: langkah "Punya kacamata Sorarin?" dengan **Pasangkan** atau **Lewati** (kacamata opsional), sebelum langkah Selesai.
- Halaman "Kacamata" di drawer: status (belum ada / tersambung sejak …), tombol "Pasangkan" (membuka QR) dan
  "Lepas pasangan".
- Desktop memakai halaman yang sama setelah login desktop (proyek A). Sampai saat itu, unpair hanya bisa
  dari HP.

## Keputusan builder (bisa dikoreksi pemilik)
- Selama online, kacamata yang diam juga mengecek `GET /devices/me` setiap 5 menit. Hanya balasan khusus
  `410 unpaired` yang menghapus token dan WiFi; `401` biasa (misalnya secret diganti atau ada bug) tidak
  menghapus apa pun.
- Server menyimpan hasil cek catatan pairing di cache selama 30 detik, jadi unpair berlaku paling lama 30 detik
  setelah kacamata online. STT, LLM dan TTS tidak menunggu R2 di setiap panggilan.
- Klaim dari pemilik yang sama diterima dan tokennya diterbitkan ulang. Kacamata yang di-reflash tapi
  catatannya masih milik akun lain baru bisa dipasangkan setelah pemilik itu unpair, supaya kacamata curian
  tidak bisa dipakai.

## Yang perlu dari pemilik
Cloudflare: bucket R2 + API token (Object Read & Write) untuk server.

## Diserahkan ke builder
Format QR (JSON ringkas), cara polling status, cara LED berkedip (thread / timer RMT), resolusi kamera untuk
memindai.
