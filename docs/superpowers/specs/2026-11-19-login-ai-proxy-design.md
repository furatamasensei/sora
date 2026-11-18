# Login Google + server perantara AI (MVP)

## Tujuan
Biaya AI hanya untuk pengguna yang login, sebagai dasar paket berlangganan nanti. Kunci API tidak boleh lagi ada
di aplikasi; pemeriksaan login harus di server supaya tidak bisa dibobol dengan mengubah APK.

## Non-goal (MVP)
Pembayaran/langganan, database, desktop dan kacamata (menyusul dengan token yang sama), multi-region.

## Bagian
1. **Server `server/` (crate Rust baru di workspace, axum)**
   - `POST /auth/google {id_token}`: verifikasi ID token Google (tanda tangan JWKS Google, `iss`, `exp`, `aud` =
     Web client ID kita), lalu balas token sesi kita (JWT HS256, berlaku 30 hari, isi `sub` + `email`).
   - **Middleware** di semua `/v1/*`: tanpa token sesi yang sah → `401`. Tidak ada jalan lain ke AI.
   - `/v1/<provider>/<path>` diteruskan ke provider (OpenRouter, Groq, Tavily) dengan kunci dari server,
     sambil mengalir (streaming). Hanya path yang dipakai Sora yang dibuka (allowlist), supaya bukan proxy
     terbuka.
   - Tanpa database: siapa pun yang login Google boleh pakai. Tabel pengguna/langganan datang bersama pembayaran.
2. **Aplikasi HP**
   - Halaman login ("Masuk dengan Google") sebelum onboarding; tanpa sesi, home dan onboarding tidak bisa dibuka.
   - Token sesi disimpan di `flutter_secure_storage`; kedaluwarsa atau `401` → kembali ke halaman login.
   - `.env` yang dibenamkan ke APK tinggal pengaturan tanpa rahasia (provider, model, kata panggilan);
     `<P>_BASE_URL` menunjuk ke server, `<P>_API_KEY` diisi token sesi saat jalan. `core` tidak perlu diubah.
     Kunci API dan password WiFi tidak lagi ikut ke APK.
3. **Deploy**: Azure Container Apps (consumption, gratis dalam kuota bulanan), region Indonesia Central (Jakarta; Singapore diblokir kebijakan Azure for Students),
   scale ke nol saat sepi. Kunci provider dan rahasia JWT disimpan sebagai secret Container App. Image dibangun
   oleh GitHub Actions dan disimpan di GitHub Container Registry (gratis), bukan di laptop.
4. **GitHub Actions hemat kuota**: satu workflow, jalan hanya saat push ke `main` yang menyentuh `server/**`,
   `core/**`, `Cargo.lock` atau workflow itu sendiri (plus tombol manual). Run lama dibatalkan kalau ada push baru
   (`concurrency`), batas waktu 20 menit, cache Cargo (`Swatinem/rust-cache`). Binary dibangun langsung di runner
   lalu disalin ke image kecil (tanpa kompilasi di dalam Docker), jadi build ulang cepat.

## Pendekatan
- **Dipilih**: server Rust sendiri di Container Apps. Kode Rust yang ada bisa dipakai ulang, autoscale tanpa ribet.
- Ditolak: Supabase/Firebase (kode AI ditulis ulang di TypeScript), VM B1s (tidak autoscale).

## Yang perlu dari pemilik
Google Cloud: OAuth client **Web** (untuk `aud` server) dan **Android** (package `com.yui.yui_companion` +
SHA-1 keystore debug). Ini hanya bisa dibuat di Google Cloud Console.

## Diketahui
Container Apps yang tidur membuat permintaan pertama sesudah sepi tertunda beberapa detik (belum diukur).
