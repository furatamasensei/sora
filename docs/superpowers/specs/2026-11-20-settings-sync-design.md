# Pengaturan ikut akun

## Tujuan
Perangkat kedua (desktop setelah HP, atau sebaliknya) tidak mengulang seluruh onboarding: pengaturan yang
sudah dibuat di perangkat pertama diwarisi lewat akun. Dari sisi UX, mengulang rekam suara itu menyebalkan.

## Batas
- Yang diwarisi: voiceprint (emb + ambang) dan "Bacakan jawaban". Model dan format voiceprint sama di HP dan
  desktop (WeSpeaker resnet34, `sora_core::voice::Voiceprint`), jadi bisa dipakai lintas perangkat.
- Non-goal: izin OS (wajib diminta per perangkat), kacamata (sudah tercatat per akun di server), riwayat versi,
  penggabungan konflik.
- Anti-goal: voiceprint tersimpan di server tanpa enkripsi; perangkat lain akun bisa membacanya.

## Pendekatan
- **Dipilih: disimpan di server per akun, dienkripsi di server** (AES-256-GCM, kunci di env `SETTINGS_KEY`).
  Jalan juga untuk login Google, tidak hanya QR.
- Ditolak: end-to-end (perangkat yang login Google tidak punya kuncinya); titip sekali lewat QR (login Google
  tetap rekam ulang, dan tidak berlaku sebaliknya).

## Desain
- Server: tabel `settings(sub, blob, updated_at)`; `GET /settings` (404 = belum ada) dan `PUT /settings`, hanya
  token sesi (bukan token kacamata). Blob = nonce + ciphertext dari JSON `{voiceprint, speak}`.
- Aplikasi: setiap voiceprint/ambang/"Bacakan jawaban" berubah → `PUT`. Onboarding → `GET` dulu; kalau ada
  voiceprint, tulis ke penyimpanan lokal dan lewati langkah rekam suara; `speak` ikut diterapkan.
- Konflik: yang terakhir menulis menang.

## Diserahkan ke builder
Paket kripto di server, bentuk JSON persis, pesan error, kapan PUT dikirim (debounce slider ambang).
