# Keuangan: catat, klasifikasi, dashboard

## Intent

Sora membantu pengguna mencatat pemasukan dan pengeluaran, lalu dashboard menunjukkan keadaan finansial mereka:
mana yang bocor, mana yang berlebih, mana yang bisa dimaksimalkan. Klasifikasi harus akurat, karena insight hanya
berguna kalau datanya benar.

## Goals

- Tiga cara mencatat: bicara dengan Sora, input manual, foto struk.
- Klasifikasi otomatis ke kategori tetap, akurat, dan belajar dari koreksi pengguna.
- Dashboard penuh chart dan tabel, bisa difilter.
- Optimistic di semua tempat; loading hanya saat benar-benar perlu (membaca struk).
- UI bersih: penjelasan teknis hanya lewat ikon info (tooltip saat ditekan).

## Non-goals

- Koneksi bank/e-wallet otomatis, multi-mata uang, berbagi dompet antar akun, ekspor.

## Anti-goals

- Spinner yang menahan pengguna saat mencatat. Angka dashboard yang salah karena kategori ngawur.

## Data (pola yang sama dengan `/memos`)

- Route baru `GET/PUT /finance`, blob per akun disegel AES-GCM via `settings::merge` (merge per id, `null` hapus).
- Transaksi `t<ms>`: `{type: "out"|"in", amount (int, rupiah), cat, sub?, need?: bool, merchant?, note?,
  at: "YYYY-MM-DD[THH:MM]", method?: "tunai"|"debit"|"kredit"|"ewallet"|"transfer", tags?: [..],
  src: "sora"|"manual"|"struk", items?: [{name, qty, price}], att?: id struk, updated}`.
- Anggaran `budget_<cat>`: `{budget: true, cat, amount}` per bulan.
- Memori merchant `m_<slug>`: `{merchant, cat, sub?}`, ditulis saat pengguna mengoreksi kategori.
- Foto struk disimpan lewat `/attachments` yang sudah ada.

## Klasifikasi (akurasi)

1. Memori merchant dulu: merchant yang pernah dikoreksi selalu ikut koreksi itu (deterministik).
2. Selain itu LLM dengan enum kategori tetap (JSON schema), contoh-contoh lokal Indonesia (Indomaret, GoFood,
   PLN, BPJS, Shopee…), dan field `need` (kebutuhan/keinginan).
3. Kategori pengeluaran: Makan & Minum, Belanja Harian, Transportasi, Tagihan & Utilitas, Tempat Tinggal, Kesehatan,
   Pendidikan, Hiburan, Langganan, Belanja, Keluarga, Sosial & Donasi, Cicilan & Utang, Tabungan & Investasi,
   Lainnya. Pemasukan: Gaji, Bonus, Usaha, Investasi, Transfer Masuk, Lainnya.
4. Struk: model vision membaca merchant, tanggal, total dan item; tiap item bisa punya kategori sendiri (struk
   supermarket campur makanan dan kebutuhan rumah dipecah).
5. Tes klasifikasi dengan mock, tanpa memanggil API berbayar.

## Pencatatan

- **Sora:** tool `keuangan` di core (add, list, summary, update, delete). "Tadi makan bakso 25 ribu" langsung
  tercatat; Sora hanya bertanya bila nominal tidak jelas.
- **Manual:** sheet dengan keypad nominal, catatan, kategori yang langsung disarankan (memori merchant + kata kunci
  lokal, LLM di latar setelah simpan); simpan langsung muncul di daftar.
- **Struk:** ambil/pilih foto → baris placeholder langsung muncul (shimmer) → terisi saat terbaca; pengguna bisa
  meninggalkan layar. Ini satu-satunya loading state.

## Dashboard

- KPI: pemasukan, pengeluaran, saldo bersih, rasio tabungan; masing-masing dengan selisih vs periode sebelumnya.
- Arus kas per hari/minggu/bulan (bar masuk vs keluar + garis saldo).
- Donut kategori; bar kategori vs anggaran.
- Heatmap kalender pengeluaran harian; pola hari dalam seminggu.
- Tabel: merchant teratas, transaksi terbesar, langganan/berulang terdeteksi.
- Insight (dihitung lokal, deterministik):
  - **Bocor:** pengeluaran kecil yang sering (jajan, ongkir, biaya admin), langganan yang berulang.
  - **Berlebih:** kategori di atas anggaran atau di atas rata-rata 3 bulan.
  - **Bisa dimaksimalkan:** sisa anggaran, kenaikan rasio tabungan, porsi keinginan vs kebutuhan.

## Filter (rekomendasi)

Periode selalu terlihat di atas; sisanya di sheet filter, filter aktif tampil sebagai chip yang bisa dihapus,
dan pilihan diingat.

1. **Periode:** Hari ini, Minggu ini, Bulan ini, Bulan lalu, 3 bulan, Tahun ini, rentang sendiri; plus toggle
   bandingkan dengan periode sebelumnya.
2. **Jenis:** semua, pengeluaran, pemasukan.
3. **Kategori & subkategori** (pilih banyak).
4. **Kebutuhan vs keinginan.**
5. **Metode pembayaran:** tunai, debit, kredit, e-wallet, transfer.
6. **Merchant/toko** (cari).
7. **Rentang nominal** (mis. hanya transaksi kecil < Rp50rb untuk melihat kebocoran).
8. **Tag** bebas (mis. "liburan bali").
9. **Hari kerja vs akhir pekan.**
10. **Sumber pencatatan:** Sora, manual, struk.

## Approaches considered

1. **Blob per akun `/finance`, seperti memos (dipilih).** Cache, optimistic save dan merge sudah ada; volume
   transaksi pribadi (ribuan/tahun) muat di satu blob.
2. Tabel Postgres per transaksi: query server lebih kuat, tapi semua agregasi dashboard toh dihitung di app, dan
   menambah lapisan sync baru.
3. Menyimpan di `/notes` (daftar): bentuk item to-do tidak cocok untuk nominal dan kategori.

## Calls made (builder's, open to correction)

- Chart: `fl_chart`. Foto: `image_picker`. Pembacaan struk lewat core (konfigurasi LLM yang sama, proxy server).
- Nominal integer rupiah; tanggal lokal.
- Shortcut: satu blob per akun; pecah per tahun bila blob mendekati batas body 1 MB.
