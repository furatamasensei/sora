# Langganan Play + kuota pemakaian AI — design

## Intent
Sorarin rilis berbayar: $10/bulan per akun. Biaya AI per akun harus dibatasi supaya untung 30% dari biaya
(definisi user: untung = 30% × biaya). Pengguna hanya melihat persentase pemakaian, tidak ada angka uang atau
detail bisnis.

## Angka (riset 2026-12-01, lihat laporan biaya)
- Google Play memotong 15% untuk langganan (Indonesia, "Rest of World", sampai jadwal baru 30 Sep 2027) → bersih $8,50.
- Biaya maks = $8,50 / 1,3 = $6,54. Server Azure (nyala terus $17,17/bln) dibagi 10 pengguna = $1,72.
- **Anggaran AI = $4,82 per akun per periode** (≈1.300 giliran suara + 120 pencarian web).
- Biaya asli per panggilan: Haiku 5.5 & gpt-audio-mini lewat OpenRouter (`usage.cost`), Groq whisper-large-v3
  $0,111/jam (min 10 dtk per request), Tavily $0,008/pencarian (PAYG; 1.000 gratis/bln tidak dikurangkan supaya aman).

## Goals
1. Pembelian langganan lewat **Google Play Billing** (wajib menurut kebijakan Play; Dodo tidak dipakai).
2. Akun tanpa langganan aktif: **seluruh app terkunci** (layar langganan setelah login), ditegakkan di server.
3. Kuota = anggaran dolar per **periode langganan Google** (bukan bulan kalender), dihitung dari biaya asli tiap
   panggilan di proxy server.
4. Kuota habis: server menolak panggilan AI sampai periode berikutnya; app memberi tahu "kuota habis" + tanggal reset.
   Fitur non-AI tetap jalan selama langganan aktif.
5. Settings app: satu baris "Pemakaian" dengan progress bar + persen. Tidak ada $ / token / giliran.
6. RTDN: perpanjang, batal, refund, on hold dari Google langsung mengubah status akun.

## Non-goals
- Dodo / pembayaran di luar Play, iOS, pembayaran di desktop.
- Paket bertingkat, top-up kuota, trial (bisa diatur di Play Console nanti, server cukup membaca status).
- Dashboard admin.

## Anti-goals
- Pengguna bisa melihat biaya/dolar/model.
- Satu purchase token dipakai banyak akun.
- Panggilan AI yang lolos tanpa tercatat (provider yang tidak bisa diukur tetap tertutup).

## Approaches (dipilih user)
- Cara hitung: **anggaran $ dari biaya asli** (dipilih) vs menebak "giliran" dari pola panggilan (meleset; 1 giliran = 1–3 panggilan model).
- Verifikasi: **Play Developer API + RTDN lewat Pub/Sub** (dipilih) vs hanya cek ulang saat periode habis (refund telat ketahuan).
- Distribusi: **Play Store + Play Billing** (dipilih) vs APK luar + Dodo vs Play + Dodo (melanggar kebijakan).

## Desain
### Server (`server/`)
- Tabel `subscriptions`: `sub` (akun), `purchase_token` (unik), `product_id`, `state`, `period_start`, `expiry`, `updated_at`.
- Tabel `usage`: (`sub`, `period_start`) → `usd` (numeric), ditambah atomik (`UPDATE … SET usd = usd + $x`).
- `POST /subscription` (session token): app kirim `purchaseToken`; server panggil
  `purchases.subscriptionsv2.get` dengan service account, cek `obfuscatedExternalAccountId` = hash `sub` akun,
  simpan, lalu `acknowledge` kalau belum.
- `POST /play/rtdn` (Pub/Sub push, diverifikasi token OIDC Google): ambil ulang status dari subscriptionsv2 dan perbarui baris.
- Middleware: semua route ber-auth kecuali `/subscription`, `/quota`, sign-in, wajib langganan aktif (`state` aktif/grace dan
  `expiry` > sekarang) → selain itu 402 `{"kode":"langganan"}`. Glasses (device token) ikut status akun pemiliknya.
- Proxy `forward`: sebelum meneruskan, `usd ≥ QUOTA_USD` → 429 `{"kode":"kuota","reset":<expiry>}`. Setelah balasan:
  - OpenRouter: server memaksa `usage.include=true`, membaca `usage.cost` dari JSON atau chunk SSE terakhir sambil tetap streaming.
  - Groq transcription: `max(10, duration)` detik × $0,111/3600 (`duration` dari `verbose_json`).
  - Tavily `search`: $0,008.
  - Path yang tidak diukur (opencode, groq chat) ditutup untuk akun berlangganan.
- `GET /quota` → `{"aktif": bool, "persen": 0–100, "reset": <tanggal>}`. Tidak ada dolar.
- `QUOTA_USD` env (default 4.82), `FREE_SUBS` env: daftar `sub` yang bebas langganan dan kuota (akun tim/tes).

### App (`app/`)
- Plugin `in_app_purchase`; produk langganan satu (`sora_bulanan`) dibuat di Play Console, harga ≈ $10 (IDR lokal).
- Setelah login: `GET /quota`; tidak aktif → layar langganan (beli, pulihkan pembelian). Beli dengan
  `obfuscatedAccountId` = hash `sub` → kirim token ke `POST /subscription`.
- Error 402/429 dari server di chat/suara → pesan singkat ("Langganan tidak aktif" / "Kuota bulan ini habis, reset <tanggal>").
- Settings: baris "Pemakaian" + `LinearProgressIndicator` + "NN%".
- Desktop: terkunci juga bila akun tidak berlangganan, dengan pesan "Berlangganan lewat app Android".
- Client: `transcribe_file` pakai `verbose_json` supaya server tahu durasinya.

### Kacamata (ESP32, `core` + `firmware`)
- Kacamata ikut status akun pemiliknya. Balasan 402 `langganan` / 429 `kuota` dari server diucapkan:
  "Langganan tidak aktif" / "Kuota bulan ini habis". Perlu ubah `core` dan flash ulang board.

### Peralihan dan Play
- Penegakan **langsung aktif** begitu server dideploy (belum ada pengguna di luar tim). Akun tim masuk `FREE_SUBS`
  sebelum deploy supaya tidak ikut terkunci.
- Play Console, produk `sora_bulanan`, service account, dan topic Pub/Sub **belum ada**. Server dibangun dan diuji dengan
  subscriptionsv2 dan RTDN palsu. Langkah setup Play yang hanya bisa dilakukan user ditulis di `docs/play-billing-setup.md`
  (termasuk upload key release, karena sekarang build release masih ditandatangani debug key).

## Constraints
- `main` diproteksi; lewat branch + PR.
- Kunci service account Play hanya di server (env), tidak pernah di app.
- Satu panggilan yang sedang berjalan boleh melewati kuota sedikit (dicek sebelum, dicatat sesudah).

## Diserahkan ke builder
- Nama tabel/kolom, bentuk migrasi, cara parsing SSE, struktur kode Dart (ikuti pola fitur yang ada).
- Teks UI persisnya (Bahasa Indonesia, ikuti gaya app).
