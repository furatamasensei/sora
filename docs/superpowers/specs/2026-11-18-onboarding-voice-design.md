# Onboarding HP dengan suara Sora

## Tujuan
Pengguna baru tidak pernah masuk ke home sebelum onboarding selesai, dan Sora menyapa dengan suaranya sendiri
di tiap langkah tanpa memakan token saat dipakai.

## Alur (Android, `app/lib/phone.dart`)
1. **Sapaan**: halaman `_Welcome` yang sekarang. Tombol "Mulai".
2. **Info izin**: "Sora butuh beberapa izin…". Tombol "Oke, lanjut".
3. **Izin satu per satu**: satu layar per izin yang belum diberikan (ikon, nama, alasan singkat dari `_why`),
   tombol "Izinkan" dan "Lewati". Yang sudah diberikan dilompati. Mikrofon dan Bluetooth tidak bisa dilewati,
   karena Sora tidak jalan tanpanya.
4. **Rekam suara**: alur rekam suara Rust yang sudah ada (muncul sendiri setelah `start()`).
5. **Selesai**: tombol "Mantap! Lanjut ke home". Baru di sini `onboarded` disimpan di SharedPreferences.

Tombol kembali dimatikan di semua langkah. Halaman Izin di drawer tetap ada untuk nanti.

## Suara
- Kalimat tiap langkah ditulis di `app/assets/onboarding/lines.txt` (satu baris = satu klip).
- Generator sekali jalan: `core/examples/onboarding_voice.rs` memakai TTS dari `.env` (OpenRouter, voice `marin`,
  `speech::speak` yang sama), lalu menulis `app/assets/onboarding/NN.pcm` (PCM 24 kHz mono). Dijalankan ulang
  hanya kalau teksnya berubah.
- Pemutaran: sinyal baru `PhoneCommand::Play { pcm }`, yang diputar Rust lewat `audio::Out` seperti balasan
  Sora, jadi orb ikut bergerak mengikuti suara. Klip sebelumnya dihentikan begitu langkah berganti.

## Pendekatan
- **Dipilih**: klip statis diputar lewat Rust. Tanpa token saat dipakai, tanpa dependensi baru, orb tetap hidup.
- Ditolak: TTS langsung saat onboarding (makan token, butuh jaringan); paket audio Flutter (dependensi baru,
  orb tidak bereaksi).

## Diputuskan builder
Teks kalimat (draf di `lines.txt`, bisa diedit lalu generate ulang), ukuran aset (±50 KB per detik suara).
