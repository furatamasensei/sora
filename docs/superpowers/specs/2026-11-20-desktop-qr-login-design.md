# Masuk ke desktop dengan QR dari HP

## Tujuan
Desktop bisa masuk ke akun Sorarin tanpa login Google di browser: HP yang sudah login memindai QR di desktop,
seperti WhatsApp Web. Login Google di desktop tetap ada; pengguna tidak dipaksa login di HP dulu (pemilik:
"app should not restrict the user"). QR hanya jalan pintas, bukan pairing: akun yang sama sudah cukup untuk
mengenali perangkat.

## Batas
- Non-goal: daftar perangkat tertaut dan logout jarak jauh (sesi tetap JWT 30 hari tanpa catatan), HP masuk
  lewat QR dari desktop, kode ketik pengganti QR.
- Anti-goal: siapa pun yang tidak memegang HP yang sudah login bisa masuk; token sesi HP disalin ke desktop.

## Pendekatan
- **Dipilih: lewat server**, meniru pairing kacamata (`pair-code`/`claim`). Server punya catatannya, tidak perlu
  satu jaringan.
- Ditolak: kirim token langsung lewat WiFi/Bluetooth (butuh jaringan yang sama, menyalin token HP, server tidak tahu).

## Alur
1. Halaman login desktop: dua tombol, "Masuk dengan Google" dan **"Masuk dengan QR"**. Yang kedua membuka
   halaman baru khusus QR (tombol kembali, judul "Masuk dengan QR", QR, langkah: 1. Buka Sorarin di HP,
   2. ☰ → Tautkan komputer, 3. Arahkan kamera ke kode ini; "Kode diperbarui otomatis").
2. Desktop: `POST /auth/qr` (tanpa login) → `{code, expires_in}`. QR berisi `sorarin-login:<code>`. Kode
   kedaluwarsa diganti otomatis tanpa ditekan.
3. Desktop polling `GET /auth/qr/<code>` tiap 2 detik: `202` menunggu; `200 {token, email, name, photo}` sudah
   disetujui → simpan sesi + profil, halaman menampilkan "Masuk…" lalu ke home; `410` kedaluwarsa → kode baru.
4. HP: menu drawer **"Tautkan komputer"** membuka kamera pemindai. Hasil `sorarin-login:<code>` →
   `POST /auth/qr/approve {code, name, photo}` dengan sesi HP → "Komputer sudah masuk" lalu tutup.

## Server
- Kode: 32 byte acak (base64url), berlaku 120 detik, disimpan di `login-codes/<code>.json`
  `{exp, approved: null | {sub, email, name, photo}}`. Kode itu satu-satunya rahasia, jadi panjang (tidak bisa ditebak).
- `approve` hanya untuk token sesi (bukan token kacamata), kode harus ada dan belum kedaluwarsa. **HP yang lebih
  dulu memindai menang** dan QR yang sudah dipindai tidak bisa dipindai lagi (pemilik): persetujuan ditulis ke
  `login-codes/<code>.approved.json` dengan `If-None-Match: *` (atomik di R2), HP berikutnya mendapat
  `400 "QR sudah dipindai HP lain"`.
- Polling butuh rahasia `x-qr-secret` dari `POST /auth/qr` yang tidak ada di QR (hash-nya disimpan), jadi orang
  yang hanya melihat layar tidak bisa mengambil sesinya.
- `GET` yang mendapati kode sudah disetujui menerbitkan sesi baru untuk `sub`/`email` itu dan **menghapus kode**
  (sekali pakai). Nama dan foto dari HP hanya untuk profil di desktop (bukan rahasia).

## Diserahkan ke builder
Paket pemindai di HP (`mobile_scanner`, butuh rebuild native + izin kamera), ukuran QR, pesan error.
