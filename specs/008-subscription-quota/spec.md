# Feature Specification: Langganan Bulanan + Kuota Pemakaian AI

**Feature Branch**: `008-subscription-quota`
**Created**: 2026-12-01
**Status**: Draft
**Input**: Langganan Google Play ($10/bulan) mengunci seluruh app; server membatasi pemakaian AI per periode langganan berdasarkan biaya asli tiap panggilan; app Settings hanya menampilkan persentase + progress bar. Desain disetujui: `docs/superpowers/specs/2026-12-01-subscription-quota-design.md`.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Berlangganan untuk membuka app (Priority: P1)

Pengguna baru login dengan Google, lalu langsung melihat layar langganan. Mereka membayar langganan bulanan lewat Google Play, dan setelah pembayaran terkonfirmasi app terbuka penuh di HP, laptop, dan kacamata yang terhubung ke akun itu. Pengguna yang ganti HP atau instal ulang bisa memulihkan langganannya tanpa membayar lagi.

**Why this priority**: Tanpa ini tidak ada pendapatan, dan biaya AI berjalan tanpa dibayar.

**Independent Test**: Dengan akun tanpa langganan, setiap fitur (chat, suara, daftar, catatan, agenda, keuangan) ditolak dan app menampilkan layar langganan. Setelah pembelian tes (verifikasi Google dipalsukan) dikirim, semua fitur terbuka.

**Acceptance Scenarios**:

1. **Given** akun yang belum pernah berlangganan, **When** pengguna login, **Then** app menampilkan layar langganan dan tidak membuka fitur lain.
2. **Given** layar langganan, **When** pembelian Google Play berhasil dan server memverifikasinya, **Then** app terbuka tanpa perlu login ulang.
3. **Given** akun yang sudah berlangganan di HP lama, **When** pengguna menekan "Pulihkan pembelian" di HP baru, **Then** langganan dikenali dan app terbuka.
4. **Given** pembelian milik akun A, **When** bukti pembelian itu dikirim atas nama akun B, **Then** server menolaknya dan akun B tetap terkunci.
5. **Given** akun tanpa langganan, **When** laptop atau kacamata akun itu memakai fitur apa pun, **Then** ditolak; laptop menampilkan "Berlangganan lewat app Android", kacamata mengucapkan "Langganan tidak aktif".

---

### User Story 2 - Pemakaian AI dibatasi per periode langganan (Priority: P1)

Setiap panggilan AI pelanggan (otak Sora, suara balasan, pengenalan suara, pencarian web, lampiran) dicatat dengan biaya aslinya. Begitu total biaya satu periode mencapai batas, permintaan AI ditolak sampai periode berikutnya dimulai saat perpanjangan. Fitur non-AI tetap jalan.

**Why this priority**: Tanpa batas, satu pengguna berat bisa menghabiskan lebih dari yang dia bayar.

**Independent Test**: Pasang batas kecil untuk akun tes, kirim panggilan AI sampai batas terlewati; panggilan berikutnya ditolak dengan alasan kuota beserta tanggal reset, sementara daftar dan catatan tetap bisa dipakai. Setelah periode baru dimulai, AI jalan lagi.

**Acceptance Scenarios**:

1. **Given** pelanggan dengan pemakaian di bawah batas, **When** Sora menjawab pertanyaan, **Then** biaya asli jawaban itu ditambahkan ke pemakaian periode ini.
2. **Given** pemakaian sudah mencapai batas, **When** pelanggan bertanya ke Sora lewat chat, suara, atau kacamata, **Then** permintaan ditolak dan pengguna diberi tahu "Kuota bulan ini habis" beserta tanggal reset, dengan bahasa sehari-hari.
3. **Given** kuota habis, **When** pengguna membuka daftar, catatan, agenda, atau keuangan, **Then** semuanya tetap bisa dipakai.
4. **Given** kuota habis, **When** langganan diperpanjang dan periode baru dimulai, **Then** pemakaian kembali ke 0% dan AI jalan lagi.
5. **Given** jenis panggilan AI yang biayanya tidak bisa diukur server, **When** dicoba lewat server, **Then** panggilan itu ditolak.

---

### User Story 3 - Melihat sisa kuota (Priority: P2)

Di halaman Settings, pengguna melihat satu baris "Pemakaian" berisi progress bar dan persentase pemakaian periode ini. Tidak ada angka uang, token, model, atau jumlah giliran.

**Why this priority**: Pengguna perlu tahu kapan kuotanya akan habis, tanpa membuka detail bisnis.

**Independent Test**: Untuk akun dengan pemakaian 37% dari batas, Settings menampilkan bar terisi kira-kira sepertiga dan teks "37%"; respons server untuk tampilan ini tidak memuat angka uang.

**Acceptance Scenarios**:

1. **Given** pemakaian 37% dari batas, **When** pengguna membuka Settings, **Then** terlihat progress bar dan "37%".
2. **Given** pemakaian melewati batas (panggilan terakhir sedikit melampaui), **When** Settings dibuka, **Then** ditampilkan 100%, tidak lebih.
3. **Given** data apa pun yang dikirim server untuk tampilan kuota, **When** diperiksa, **Then** tidak ada nilai uang, token, atau nama model di dalamnya.

---

### User Story 4 - Status langganan mengikuti Google secara langsung (Priority: P2)

Perpanjangan, pembatalan, refund, dan pembayaran tertunda di Google Play langsung mengubah status akun tanpa menunggu pengguna membuka app.

**Why this priority**: Refund yang tidak terdeteksi berarti pengguna memakai AI gratis sampai akhir periode.

**Independent Test**: Kirim notifikasi Google palsu (dengan verifikasi sumber dipalsukan) untuk refund; akun langsung terkunci. Kirim notifikasi perpanjangan; periode baru dimulai dan pemakaian kembali ke 0%.

**Acceptance Scenarios**:

1. **Given** pelanggan aktif, **When** Google mengabarkan refund atau pencabutan, **Then** akun terkunci saat itu juga.
2. **Given** pelanggan membatalkan langganan, **When** periode berjalan belum habis, **Then** app tetap terbuka sampai akhir periode, lalu terkunci.
3. **Given** pembayaran perpanjangan gagal dan Google memberi masa tenggang, **When** masa tenggang berjalan, **Then** app tetap terbuka; setelah masa tenggang habis tanpa pembayaran, akun terkunci.
4. **Given** notifikasi yang tidak berasal dari Google, **When** diterima server, **Then** ditolak dan tidak mengubah apa pun.

### Edge Cases

- Dua panggilan AI berjalan bersamaan tepat di batas kuota: keduanya boleh selesai; pemakaian boleh melampaui batas paling banyak sebesar panggilan yang sedang berjalan, dan tampilan tetap 100%.
- Panggilan AI gagal di provider (error, putus di tengah streaming): yang dicatat hanya biaya yang dilaporkan provider; kalau provider tidak melaporkan biaya, tidak dicatat.
- Notifikasi Google datang dua kali atau tidak berurutan: status selalu diambil ulang dari Google, jadi hasil akhirnya sama.
- Akun tim/tes dalam daftar bebas: tidak perlu langganan dan tidak dibatasi kuota.
- Verifikasi ke Google sedang gagal (Google tidak bisa dihubungi): status terakhir yang tersimpan tetap dipakai; pembelian baru diminta dicoba lagi.
- Pengenalan suara yang lebih pendek dari 10 detik tetap dihitung 10 detik (aturan tagihan provider).
- App versi lama tanpa layar langganan: setelah server aktif, permintaan ditolak dengan pesan umum; pengguna perlu memperbarui app.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Pembelian langganan MUST lewat Google Play Billing, satu produk bulanan.
- **FR-002**: Server MUST memverifikasi setiap bukti pembelian langsung ke Google sebelum membuka akun, dan MUST menolak bukti yang terikat ke akun lain.
- **FR-003**: Semua layanan server yang memerlukan login MUST menolak akun tanpa langganan aktif, kecuali layanan untuk membeli/memulihkan langganan, melihat status kuota, dan login.
- **FR-004**: Langganan dianggap aktif selama periodenya belum berakhir, termasuk masa tenggang dari Google; dibatalkan tetap aktif sampai akhir periode; refund/pencabutan langsung tidak aktif.
- **FR-005**: Kacamata dan laptop MUST mengikuti status langganan akun pemiliknya.
- **FR-006**: Server MUST mencatat biaya asli tiap panggilan AI pelanggan: biaya yang dilaporkan penyedia model, durasi audio pengenalan suara (minimal 10 detik) × tarif, dan tarif per pencarian web.
- **FR-007**: Server MUST menolak panggilan AI saat pemakaian periode berjalan sudah mencapai batas, dengan alasan "kuota" dan tanggal reset.
- **FR-008**: Periode kuota MUST mengikuti periode langganan dari Google; pemakaian mulai dari 0 di setiap periode baru.
- **FR-009**: Batas per periode MUST bisa diatur di server tanpa rilis app (bawaan setara $4,82).
- **FR-010**: Jenis panggilan AI yang biayanya tidak bisa diukur MUST ditutup.
- **FR-011**: Server MUST menerima kabar perubahan langganan dari Google secara langsung, memverifikasi sumbernya, dan memperbarui status akun.
- **FR-012**: App MUST menampilkan layar langganan (beli, pulihkan pembelian) untuk akun tanpa langganan aktif, dan menutup akses ke semua fitur lain.
- **FR-013**: App MUST menampilkan pemakaian di Settings sebagai progress bar + persentase (0–100), tanpa angka uang/token/model/giliran.
- **FR-014**: Saat permintaan ditolak karena langganan atau kuota, app, laptop, dan kacamata MUST memberi tahu pengguna dalam bahasa Indonesia sehari-hari (dengan tanggal reset untuk kuota), tanpa kode atau istilah teknis.
- **FR-015**: Server MUST punya daftar akun bebas (tim/tes) yang tidak perlu langganan dan tidak dibatasi kuota.
- **FR-016**: Penegakan langganan aktif begitu server dideploy.

### Key Entities

- **Langganan**: milik satu akun; bukti pembelian Google (unik), produk, status, awal periode, akhir periode.
- **Pemakaian**: total biaya AI satu akun dalam satu periode langganan.
- **Daftar akun bebas**: akun yang dibebaskan dari langganan dan kuota.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% permintaan dari akun tanpa langganan aktif ditolak (diuji di semua layanan yang memerlukan login).
- **SC-002**: Total biaya yang dicatat server untuk satu sesi uji berbeda kurang dari 1% dari biaya yang dilaporkan penyedia untuk panggilan yang sama.
- **SC-003**: Pemakaian satu periode tidak pernah melampaui batas lebih dari biaya satu giliran percakapan.
- **SC-004**: Refund atau pencabutan mengunci akun dalam 1 menit setelah Google mengirim kabar.
- **SC-005**: Pengguna baru dapat menyelesaikan pembelian dan masuk ke app dalam waktu kurang dari 2 menit.
- **SC-006**: Tidak ada nilai uang, token, atau nama model di tampilan kuota maupun di data yang dikirim untuk tampilan itu.

## Assumptions

- Play Console, produk langganan, service account, dan saluran notifikasi Google belum disiapkan; fitur dibangun dan diuji dengan respons Google palsu. Langkah setup yang hanya bisa dilakukan pemilik ditulis terpisah.
- Harga ditetapkan di Play Console (≈ $10, harga lokal IDR); app tidak menyimpan harga.
- Batas bawaan $4,82: bersih $8,50 setelah potongan Play 15%, untung 30% dari biaya, server dibagi 10 pengguna.
- Kuota gratis bulanan pencarian web tidak dikurangkan (dihitung penuh supaya aman).
- Pencarian tempat (Google Places) sudah dibatasi di kuota gratisnya, jadi tidak dihitung ke pemakaian.
- Belum ada pengguna di luar tim; akun tim dimasukkan ke daftar bebas sebelum deploy.
- iOS, pembayaran di luar Play, paket bertingkat, top-up, dan dashboard admin di luar cakupan.
