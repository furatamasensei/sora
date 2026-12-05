// Plain-word reasons for every reason_id of the contract. The extension also has these as i18n keys;
// the table is the fallback (and what tests read without a browser).

export const REASON_TEXTS = {
  scan_hidden_instruction: "Ada teks tersembunyi yang menyuruh AI melakukan sesuatu.",
  scan_visible_instruction: "Halaman ini berisi kalimat yang menyuruh AI melakukan sesuatu.",
  scan_attr_instruction: "Ada perintah tersembunyi di keterangan gambar, judul, atau komentar halaman.",
  scan_invisible_chars: "Ada huruf tak terlihat yang bisa menyembunyikan perintah.",
  scan_hidden_large: "Ada banyak teks tersembunyi di halaman ini.",
  scan_js_link: "Ada tautan yang menjalankan kode, bukan membuka halaman.",
  scan_form_cross_origin: "Formulir berisi data rahasia dikirim ke situs lain.",
  scan_login_frame: "Ada formulir login dari situs lain di dalam halaman ini.",
  scan_http_secret: "Halaman ini tidak memakai koneksi aman padahal meminta data rahasia.",
  scan_host_ip: "Alamat situs ini berupa angka, bukan nama situs yang biasa.",
  scan_host_lookalike: "Nama situs ini mirip situs lain yang mungkin tidak asli.",
  scan_link_mismatch: "Ada tautan yang menampilkan alamat berbeda dari tujuan sebenarnya.",
  scan_overlay_trap: "Ada lapisan tak terlihat di atas halaman yang bisa membelokkan klik.",
  scan_meta_refresh: "Halaman ini akan pindah sendiri ke situs lain.",
  scan_auto_download: "Halaman ini menawarkan unduhan berkas yang bisa berbahaya.",
  scan_many_hidden_inputs: "Formulir ini punya banyak kolom tersembunyi.",
  refuse_suspicious: "Halaman ini belum bisa kupastikan aman, jadi aku hanya membaca dan tidak menekan atau mengisi apa pun.",
  refuse_secret: "Aku tidak pernah mengisi kata sandi, nomor kartu, atau kode rahasia.",
  refuse_payment: "Bagian pembayaran kamu yang lanjutkan, ya. Aku tidak menekan tombol bayar.",
  refuse_send_needs_card: "Aku perlu kamu memeriksa dulu isi pesannya sebelum dikirim.",
  refuse_site_not_allowed: "Kamu belum mengizinkan aku bertindak di situs ini.",
  refuse_task_limit: "Sudah cukup banyak langkah. Mau lanjut lagi?",
  refuse_busy: "Aku lagi mengerjakan tugas lain di browser.",
  refuse_internal_page: "Halaman pengaturan browser dan berkas di komputer tidak bisa kubaca.",
  refuse_download: "Aku tidak mengunduh berkas atau menjalankan unduhan.",
  refuse_file_input: "Aku tidak bisa memilih berkas dari komputer kamu.",
  refuse_unknown_submit: "Aku nggak bisa memastikan tombol ini akan melakukan apa, jadi aku berhenti di sini.",
  ask_site: "Izinkan Sora bertindak di situs ini?",
  card_send: "Periksa dulu pesan ini sebelum dikirim.",
  card_irreversible: "Tindakan ini tidak bisa dibatalkan.",
  card_navigate: "Sora akan membuka situs lain. Lanjut?",
};

/**
 * The plain sentence for a reason id. In the extension chrome.i18n supplies the user's language;
 * outside it (Node tests, the bridge) the Indonesian table above is used.
 */
export function reasonText(reason_id, lang) {
  const i18n = globalThis.chrome && globalThis.chrome.i18n;
  if (i18n && typeof i18n.getMessage === "function") {
    const text = i18n.getMessage(reason_id);
    if (text) return text;
  }
  return REASON_TEXTS[reason_id] || REASON_TEXTS.refuse_suspicious;
}