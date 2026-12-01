// The public pages of sorarin.app, plain HTML: the home page and the privacy policy Google Play links to.

const CONTACT = "support@sorarin.app";

const page = (title: string, body: string) => `<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<meta name="description" content="Sora, asisten suara pribadi yang mengenali suaramu.">
<style>
  :root { color-scheme: light dark; --fg: #1b1b1f; --muted: #5e5e66; --bg: #fdfcff; --line: #e3e2e8; --accent: #4f5bd5; }
  @media (prefers-color-scheme: dark) { :root { --fg: #e4e1e9; --muted: #a9a8b1; --bg: #131316; --line: #2c2c31; --accent: #b9c3ff; } }
  * { box-sizing: border-box; }
  body { margin: 0; font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: var(--fg); background: var(--bg); }
  main { max-width: 720px; margin: 0 auto; padding: 48px 24px 64px; }
  h1 { font-size: 2rem; line-height: 1.2; margin: 0 0 8px; }
  h2 { font-size: 1.15rem; margin: 32px 0 8px; }
  p, li { color: var(--fg); }
  .muted { color: var(--muted); }
  a { color: var(--accent); }
  ul { padding-left: 1.2em; }
  footer { border-top: 1px solid var(--line); margin-top: 48px; padding-top: 16px; font-size: .9rem; color: var(--muted); }
</style>
</head>
<body><main>
${body}
<footer><a href="/">Sora</a> · <a href="/privasi">Kebijakan Privasi</a> · <a href="mailto:${CONTACT}">${CONTACT}</a></footer>
</main></body>
</html>`;

export const home = page(
  "Sora — asisten suara pribadi",
  `<h1>Sora</h1>
<p class="muted">Asisten suara pribadi di HP, laptop, dan kacamata pintar.</p>
<p>Panggil Sora, lalu bicara seperti ke teman: catat tugas, atur agenda, cari tempat terdekat, tanya apa saja, atau minta dia
membaca lampiran. Sora hanya menuruti suaramu sendiri, karena setiap perintah dicek dulu dengan rekaman suara pemiliknya.</p>
<h2>Berlangganan</h2>
<p>Sora tersedia dengan langganan bulanan lewat Google Play. Langganan bisa dibatalkan kapan saja dari Google Play.</p>
<h2>Bantuan</h2>
<p>Ada pertanyaan? Kirim email ke <a href="mailto:${CONTACT}">${CONTACT}</a>.</p>`,
);

export const privacy = page(
  "Kebijakan Privasi — Sora",
  `<h1>Kebijakan Privasi</h1>
<p class="muted">Berlaku sejak 1 Desember 2026.</p>
<p>Halaman ini menjelaskan data apa yang dipakai aplikasi Sora (Android, komputer, dan kacamata pintar yang tersambung),
untuk apa, dan ke mana data itu dikirim.</p>

<h2>Akun</h2>
<p>Kamu masuk dengan akun Google. Kami menerima nama, alamat email, foto profil, dan ID akun Google untuk mengenali akunmu.</p>

<h2>Suara</h2>
<ul>
<li>Rekaman suara pemilik (voiceprint) dipakai untuk memastikan hanya kamu yang bisa memberi perintah. Voiceprint disimpan di
perangkat dan di akunmu (terenkripsi) supaya perangkat lain di akun yang sama tidak perlu merekam ulang.</li>
<li>Ucapan baru dikirim untuk diubah jadi teks setelah lolos pengecekan suara pemilik. Audio dikirim ke Groq (pengenal suara)
lewat server kami, dan tidak kami simpan.</li>
</ul>

<h2>Percakapan dan data yang kamu simpan</h2>
<ul>
<li>Pertanyaanmu dan konteks yang dibutuhkan (misalnya isi daftar tugas yang ditanyakan) dikirim lewat server kami ke penyedia
model AI melalui OpenRouter (model Anthropic Claude), dan jawaban yang dibacakan diubah jadi suara oleh model audio OpenAI lewat
OpenRouter. Pencarian web memakai Tavily.</li>
<li>Riwayat percakapan, daftar tugas, catatan, agenda, catatan keuangan, pengaturan, dan lampiran yang kamu unggah disimpan di
server kami dalam keadaan terenkripsi (AES-256-GCM) dan hanya bisa dibuka oleh akunmu.</li>
<li>Kalau kamu memberi rating pada jawaban Sora, pertanyaan dan jawaban itu disimpan tanpa nama atau email untuk menilai
kualitas jawaban.</li>
</ul>

<h2>Izin di perangkat</h2>
<ul>
<li><strong>Mikrofon</strong>: mendengar kata panggilan dan perintahmu.</li>
<li><strong>Kamera</strong>: hanya saat kamu meminta Sora melihat sesuatu atau memotret.</li>
<li><strong>Lokasi</strong>: hanya saat kamu bertanya hal yang butuh lokasi (misalnya tempat terdekat). Pencarian tempat memakai
Google Places atau OpenStreetMap.</li>
<li><strong>Kontak dan telepon</strong>: hanya saat kamu meminta Sora menelepon atau mengirim pesan ke seseorang.</li>
<li><strong>Bluetooth</strong>: menyambungkan kacamata pintar Sora.</li>
<li><strong>Notifikasi</strong>: pengingat tugas dan agenda.</li>
</ul>

<h2>Google Kalender</h2>
<p>Kalau kamu menyambungkan Google Kalender, kami menyimpan token akses kalender (terenkripsi) untuk menyinkronkan agenda. Kamu
bisa memutuskannya kapan saja dari pengaturan akun Google.</p>

<h2>Pembayaran</h2>
<p>Langganan dibayar lewat Google Play. Kami tidak pernah melihat data kartu atau rekeningmu. Kami hanya menyimpan bukti
pembelian dari Google, status langganan, dan total pemakaian AI di periode langganan berjalan untuk menerapkan kuota.</p>

<h2>Statistik pemakaian dan laporan error</h2>
<ul>
<li>Aplikasi Android memakai Google Analytics for Firebase untuk mengetahui cara aplikasi dipakai: layar yang dibuka, fitur dan
alat Sora yang dipakai (misalnya "cari web" atau "daftar"), mode suara atau teks, langkah pendaftaran dan langganan, rating
jawaban, serta data perangkat dan perkiraan negara yang dikumpulkan Google. Yang dicatat hanya jenis kejadiannya. Isi
percakapan, ucapan, catatan, kontak, lokasi, dan email tidak pernah dikirim ke statistik ini.</li>
<li>Saat aplikasi error atau berhenti mendadak, Firebase Crashlytics mengirim laporan teknis (jenis error, baris kode, model
perangkat, versi aplikasi) supaya kami bisa memperbaikinya.</li>
</ul>

<h2>Yang tidak kami lakukan</h2>
<ul>
<li>Kami tidak menjual datamu dan tidak memakai datamu untuk iklan.</li>
<li>Kami tidak membagikan datamu selain ke penyedia layanan di atas, sebatas yang dibutuhkan untuk menjawab permintaanmu.</li>
</ul>

<h2>Menghapus data</h2>
<p>Untuk menghapus akun beserta semua datamu dari server kami, kirim email dari alamat akunmu ke
<a href="mailto:${CONTACT}">${CONTACT}</a>. Data di perangkat terhapus saat aplikasi di-uninstall atau datanya dibersihkan.</p>

<h2>Kontak</h2>
<p>Pertanyaan soal privasi: <a href="mailto:${CONTACT}">${CONTACT}</a>.</p>`,
);

export const notFound = page("Tidak ditemukan — Sora", `<h1>Halaman tidak ditemukan</h1><p><a href="/">Kembali ke beranda</a></p>`);
