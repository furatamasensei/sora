# Galeri foto di server (R2)

## Tujuan
Foto yang sengaja diminta ("hi sora, fotoin dong") tersimpan di server per akun Google, supaya bisa dilihat dan
diunduh dari HP maupun desktop. Foto untuk penjelasan/terjemahan tidak disimpan, supaya hemat storage.

## Batas
- **Hanya `ambil_foto`** (`core/src/tools.rs`) yang diunggah. `lihat_kamera` tidak pernah diunggah.
- Non-goal: hapus/edit foto, album, berbagi ke orang lain, kuota per pengguna, thumbnail di server.
- Anti-goal: foto `lihat_kamera` ikut tersimpan; foto satu akun bisa dibaca akun lain.

## Pendekatan
- **Dipilih: foto lewat server.** App → `sorarin-server` (cek token sesi) → Cloudflare R2. Pemeriksaan login di
  satu tempat, kunci R2 hanya di server. Paling sederhana dan aman.
- Ditolak: app langsung ke R2 pakai presigned URL (lebih ringan untuk server, tapi alur dua langkah).
- Storage: R2 (gratis 10 GB/bulan, egress gratis), bukan Azure Blob (gratis hanya 5 GB selama 12 bulan).
  Disk Container App tidak dipakai karena hilang saat scale ke nol.

## Bagian
1. **Server** (`server/`)
   - Rute baru di belakang middleware sesi yang sudah ada:
     - `POST /photos/{name}` body JPEG → simpan ke R2 `photos/<sub>/<name>`.
     - `GET /photos` → daftar `[{name, size, time}]` milik `sub` itu, terbaru dulu.
     - `GET /photos/{name}` → JPEG-nya.
   - `name` divalidasi (hanya `IMG_…​.jpg`, tanpa `/` atau `..`); `sub` selalu dari token, tidak dari request.
   - Akses R2 lewat API S3. Pilihan saya: crate `rusty-s3` (hanya tanda tangan SigV4, memakai `reqwest` yang sudah ada).
   - Secret baru di Container App: `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET`.
2. **Unggah (Rust, jalur yang sama untuk HP dan desktop)**
   - Saat `ambil_foto` berhasil, JPEG ditulis dulu ke folder antrean lokal di data app, lalu diunggah di
     belakang layar. Balasan Sora tidak menunggu unggahan.
   - Gagal (offline, server tidur) → tetap di antrean, dicoba lagi saat app jalan berikutnya / sesi baru. Berhasil →
     dihapus dari antrean.
3. **Optimistic UI**
   - Foto baru langsung muncul di Galeri dari antrean lokal dengan tanda "mengunggah", tanpa menunggu server.
     Begitu terunggah, tandanya hilang. Daftar server dan antrean lokal digabung berdasarkan `name`.
4. **Halaman Galeri (satu widget untuk HP dan desktop)**
   - Menu "Galeri" di drawer HP dan desktop membuka halaman yang sama (file baru `app/lib/gallery.dart`).
   - Grid foto, terbaru dulu; ketuk → lihat penuh dengan tombol unduh.
   - Tombol "Unduh semua" di app bar. Android: masuk ke galeri ponsel (album "Sorarin"). Desktop: folder
     `Downloads/Sorarin`. Yang sudah ada dilewati.
5. **Login Google di desktop**
   - `google_sign_in` tidak mendukung Linux/Windows, jadi desktop memakai alur OAuth browser + redirect
     `localhost` (PKCE) dengan OAuth client **Desktop**; ID token-nya ditukar ke `/auth/google` seperti di HP.
   - Server: client ID Desktop ditambahkan ke `GOOGLE_CLIENT_IDS`.
   - Halaman login, avatar, dan halaman profil memakai widget yang sama dengan HP; tanpa sesi, desktop tidak
     bisa memakai AI (sama seperti HP). Token sesi juga dipakai desktop untuk semua panggilan AI.

## Di luar proyek ini (proyek B, menyusul)
Pairing kacamata lewat QR: HP/desktop menampilkan QR, kacamata memindainya dengan kameranya. Kacamata tidak
terikat ke akun mana pun, dan bisa di-unpair dari UI lalu di-pair ulang oleh pemilik baru. Sesudah pairing,
kacamata mengunggah foto `ambil_foto` dan memanggil AI sendiri dengan token kacamata. Selama B belum ada,
kacamata tetap memakai kunci dari `.env` (`send_config`), dan foto yang diambil saat jalan sendiri hanya
tersimpan di kartu SD.
- Kacamata hanya bisa dipakai setelah diaktivasi lewat pairing, dan foto miliknya masuk ke akun pemilik
  kacamata. Karena itu B dikerjakan **sebelum** A.
- Setelah unpair, server langsung menolak token kacamata. Begitu kacamata online lagi, ia kembali ke mode
  "belum dipasangkan".
- LED putih: mati = off, menyala redup terus = on dan sudah dipasangkan, berkedip = pairing. LED WS2812 di
  GPIO48 sudah diuji di board ini pada 2026-11-19 (RMT, firmware uji) dan menyala.

## Keputusan builder (bisa dikoreksi pemilik)
- Tiap foto di antrean dicatat bersama `sub` akun saat diambil, dan hanya diunggah dengan sesi akun itu.
  Akun lain yang login tidak pernah mengunggahnya.
- Foto yang diambil sebelum jam diset (sekarang namanya `IMG.jpg`) diberi nama unik `IMG_<acak>.jpg`. Kalau nama
  yang dikirim lewat `POST` sudah ada, server menolak dengan `409`, dan app menganggap foto itu sudah terunggah.

## Yang perlu dari pemilik
- Cloudflare: bucket R2 + API token (Object Read & Write untuk bucket itu).
- Google Cloud Console: OAuth client tipe **Desktop**.

## Diserahkan ke builder
Struktur file antrean, cara menggabungkan daftar, layout grid, plugin untuk menyimpan ke galeri Android.
