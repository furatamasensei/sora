# Feature Specification: Lampiran disimpan di R2

**Feature Branch**: `009-r2-attachments`
**Created**: 2026-12-02
**Status**: Draft
**Input**: Simpan semua file user (lampiran to-do: PDF, gambar, audio; maks 10 MB) di Cloudflare R2, bukan di Postgres. Server tetap satu-satunya yang memegang kunci R2; rute /attachments tetap sama (upload, download, hapus), hanya akun pemilik yang bisa membaca file-nya, isi file tetap disegel. Postgres hanya menyimpan catatan. Lampiran lama dipindah ke R2 lalu blob-nya dihapus dari Postgres. Alasan: aturan pemilik (R2 untuk file user, Postgres untuk data) dan biaya (storage database gratis 1 GB lalu $0,35/GB; R2 gratis 10 GB lalu $0,015/GB).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Lampiran baru tersimpan di penyimpanan file (Priority: P1)

Pengguna melampirkan PDF, gambar atau audio ke tugas to-do, lalu membukanya lagi kapan saja dari perangkat mana pun dengan akunnya. Bagi pengguna tidak ada yang berubah; di belakang layar isi file tidak lagi masuk database data.

**Why this priority**: Aturan pemilik dan biaya: setiap lampiran baru yang masuk database menambah biaya penyimpanan yang 23× lebih mahal dan menghabiskan jatah gratis database.

**Independent Test**: Unggah satu lampiran, unduh kembali (isi identik), dan pastikan database data hanya berisi catatannya (tanpa isi file) sementara penyimpanan file berisi satu objek yang tersegel.

**Acceptance Scenarios**:

1. **Given** pengguna masuk, **When** ia melampirkan PDF 2 MB ke tugas, **Then** lampiran tampil di tugas dan bisa dibuka dengan isi yang sama persis.
2. **Given** lampiran milik akun A, **When** akun B mencoba membukanya, **Then** ditolak seperti file yang tidak ada.
3. **Given** lampiran tersimpan, **When** isi objek di penyimpanan file dibaca langsung, **Then** isinya tersegel (tidak terbaca sebagai file aslinya).
4. **Given** pengguna menghapus lampiran, **When** penghapusan selesai, **Then** catatan dan objek file-nya sama-sama hilang.

---

### User Story 2 - Lampiran lama dipindahkan tanpa hilang (Priority: P2)

Lampiran yang sudah diunggah sebelum perubahan ini tetap bisa dibuka seperti biasa, sementara isinya dipindah ke penyimpanan file dan dikosongkan dari database.

**Why this priority**: Tanpa pemindahan, database tetap membawa isi file lama; tanpa kehati-hatian, lampiran pengguna bisa hilang.

**Independent Test**: Sebelum pemindahan catat jumlah dan ukuran lampiran; sesudahnya setiap lampiran bisa diunduh dengan isi yang sama, dan database tidak lagi menyimpan isi file.

**Acceptance Scenarios**:

1. **Given** N lampiran lama di database, **When** pemindahan dijalankan, **Then** N objek ada di penyimpanan file dan setiap lampiran terunduh identik.
2. **Given** pemindahan terhenti di tengah, **When** dijalankan lagi, **Then** ia melanjutkan tanpa duplikat dan tanpa kehilangan.
3. **Given** satu lampiran gagal diunggah ke penyimpanan file, **When** pemindahan selesai, **Then** isi lampiran itu tetap utuh di database dan dilaporkan.

---

### Edge Cases

- Penyimpanan file tidak bisa dihubungi saat unggah: unggahan gagal dengan pesan biasa ("lagi nggak bisa dibuka, coba lagi nanti"), tidak ada catatan setengah jadi.
- Penyimpanan file tidak bisa dihubungi saat unduh: pesan yang sama; catatan tidak dihapus.
- Hapus saat objek sudah tidak ada di penyimpanan file: catatan tetap terhapus (hapus berulang aman).
- File lebih dari 10 MB atau jenis yang tidak didukung: tetap ditolak seperti sekarang.
- Unduh lampiran lama yang belum dipindah (selama masa transisi): tetap berhasil dari database.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Isi setiap lampiran baru MUST disimpan di penyimpanan file (R2), tidak di database data.
- **FR-002**: Database MUST hanya menyimpan catatan lampiran: id, pemilik, nama, jenis, ukuran, waktu, dan letak objeknya.
- **FR-003**: Isi lampiran MUST disegel sebelum disimpan dan hanya dibuka oleh server untuk akun pemiliknya.
- **FR-004**: Hanya server yang MUST memegang kunci penyimpanan file; app tidak pernah menerimanya.
- **FR-005**: Cara app mengunggah, mengunduh dan menghapus lampiran MUST tetap sama (tanpa perubahan di app).
- **FR-006**: Akun lain MUST mendapat jawaban "tidak ada" untuk lampiran yang bukan miliknya.
- **FR-007**: Menghapus lampiran MUST menghapus catatan dan objek file-nya.
- **FR-008**: Lampiran lama MUST dipindah ke penyimpanan file; isi di database dikosongkan hanya setelah objeknya terbukti tersimpan.
- **FR-009**: Pemindahan MUST bisa diulang dengan aman dan melaporkan jumlah yang dipindah, dilewati dan gagal.
- **FR-010**: Batas ukuran (10 MB) dan jenis file yang diterima MUST tetap seperti sekarang.

### Key Entities

- **Lampiran (catatan)**: milik satu akun; nama, jenis, ukuran, waktu unggah, letak objek di penyimpanan file.
- **Objek file**: isi lampiran yang tersegel di penyimpanan file, satu per lampiran.

## Success Criteria *(mandatory)*

- **SC-001**: 100% lampiran baru tidak menambah isi file di database (diukur dari ukuran tabel lampiran sebelum/sesudah 10 unggahan).
- **SC-002**: Setelah pemindahan, 100% lampiran lama terunduh identik (perbandingan sidik isi) dan isi file di database = 0.
- **SC-003**: Pengguna tidak melihat perbedaan: unggah dan buka lampiran 2 MB tetap selesai dalam waktu yang sama dengan sebelumnya (selisih ≤ 1 detik).
- **SC-004**: Biaya penyimpanan lampiran per GB turun dari $0,35 ke $0,015 setelah jatah gratis habis.

## Assumptions

- Bucket R2 sudah dibuat pemilik; server butuh kredensial baca/tulis untuk bucket itu (diberikan pemilik, disimpan sebagai secret server).
- Segel yang dipakai sama dengan data akun lain di server sekarang.
- Satu objek per lampiran; tidak ada akses langsung app ke R2 (tanpa presigned URL), sesuai desain galeri yang dipilih sebelumnya.
- Jumlah lampiran lama kecil (tahap awal produk), sehingga pemindahan sekali jalan sudah cukup.
