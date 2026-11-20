# Data server di Postgres (Neon), R2 hanya untuk file

## Tujuan
Pemilik: "R2 should only store user files such as images and alike. data should be stored in postgres database.
clean it up." Semua catatan server (pairing kacamata, kode pairing, kode login QR) pindah ke Postgres; R2 tidak
dipakai server sampai Galeri menyimpan file di sana.

## Batas
- Non-goal: Galeri/file di R2 (proyek sendiri), tabel pengguna/langganan.
- Anti-goal: kacamata yang sudah dipasangkan jadi lepas karena pindah penyimpanan; rahasia (connection string) masuk git.

## Pendekatan
- **Dipilih: Neon** (pemilik), project `sorarin` (`round-tree-63376948`), region `aws-ap-southeast-1`, scale-to-zero
  seperti server.
- Ditolak: Azure Flexible Server (memotong kredit Students ~$13/bulan).
- Driver (pilihan builder): `tokio-postgres` + `tokio-postgres-rustls` (ring, `webpki-roots`, sudah ada di lockfile)
  + `deadpool-postgres` untuk pool yang menyambung ulang setelah Neon tidur. Ringan untuk build di laptop 7 GB dan
  musl di CI. Server memakai connection string **direct** (bukan `-pooler`): koneksinya sedikit dan statement
  ter-prepare aman.

## Skema (`server/migrations/001_init.sql`, dijalankan saat server mulai, idempoten)
- `devices (id text primary key, owner_sub text not null, paired_at bigint not null)` + index `owner_sub`
  (menggantikan `devices/*.json` dan penanda `owners/*`).
- `pair_codes (code text primary key, sub text not null, exp bigint not null)`; klaim =
  `DELETE … RETURNING` (sekali pakai, atomik).
- `login_codes (code text primary key, exp bigint not null, secret_hash text not null, approved_sub text,
  approved_email text, approved_name text, approved_photo text)`.
  - Approve: `UPDATE … SET approved_* WHERE code=$1 AND exp>now AND approved_sub IS NULL` → 0 baris =
    `400 "QR sudah dipindai HP lain"` / kode tidak berlaku (HP pertama menang, atomik).
  - Poll yang mendapati sudah disetujui: `DELETE … WHERE code=$1 AND approved_sub IS NOT NULL RETURNING` →
    sesi diterbitkan sekali saja.
- Kode kedaluwarsa dihapus sekalian saat membuat kode baru (`DELETE … WHERE exp < now`), jadi tidak menumpuk.

## Kode
- `store.rs` (Store/R2Store/MemStore) diganti `db.rs`: pool + fungsi per kebutuhan. Env `R2_*` tidak lagi wajib;
  `DATABASE_URL` wajib.
- Tes server memakai Postgres sungguhan: lokal ke branch Neon `dev` (`TEST_DATABASE_URL`), CI ke service container
  `postgres:17` di GitHub Actions. Tiap tes memakai schema acak sendiri, jadi bisa paralel.

## Pindah data
Pairing yang ada di R2 diimpor sekali ke tabel `devices` (skrip sekali jalan, kredensial R2 dari secret Container
App, tidak disimpan), lalu objek R2 lama dihapus. Kode pairing/login yang sedang berlaku tidak dipindah (umurnya
menit).

## Deploy
`DATABASE_URL` jadi secret Container App; `R2_*` dilepas dari Container App. Workflow CI menambah service
`postgres` untuk tes.
