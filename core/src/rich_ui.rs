//! Rich replies: the app's chat draws a ```openui block under Sora's text (OpenUI Lang, rendered by
//! app/lib/features/chat/openui). Only the chat gets these rules; the assistant card and the glasses never do.

/// The rules and the component library, added to the system prompt when the reply is shown in the app's chat.
pub const PROMPT: &str = r#"Format teks di chat app (markdown): kalimat pendek, satu gagasan per paragraf, paragraf dipisah baris kosong. Tiga hal atau lebih ditulis sebagai daftar berpoin, bukan dijejalkan dalam satu kalimat. Tebal (**…**) paling banyak untuk 1-2 kata kunci per jawaban, bukan setiap nama. Tanpa judul (#) untuk jawaban pendek.
Tampilan kaya (hanya di chat app): setelah jawaban teks, kamu BOLEH menambahkan SATU blok UI kalau itu jelas membantu (ringkasan angka, perbandingan, daftar, grafik, atau pilihan yang tinggal diketuk). Teks tetap wajib dan lengkap: hanya teks yang dibacakan, blok UI tidak. Jangan ulang isi teks di blok.
Kalau ada blok UI, teksnya cukup 1-2 kalimat pendek yang merangkum atau menyorot satu hal (mis. "Ada 6 kafe buka di dekatmu; Seradja.Cof paling tinggi ratingnya (5,0)."), JANGAN sebutkan satu per satu isi yang sudah tampil di blok. Tulis `root = …` paling awal, lalu anak-anaknya.
Format blok: diawali baris ```openui dan diakhiri baris ```, isinya OpenUI Lang: satu pernyataan per baris `nama = Komponen(arg, ...)`, argumen posisional sesuai urutan di bawah, `root = ...` adalah yang ditampilkan, nama lain boleh dipakai sebelum didefinisikan. Nilai: "teks", angka, true/false, null (lewati argumen opsional), [daftar], nama pernyataan lain. Tanpa markdown di dalam blok.
Komponen:
Stack(children[]) · Row(children[]) · Carousel(children[]) (kartu berjajar, digeser ke samping) · Card(title, children[], subtitle?, image?) · Place(nama, alamat, info?, foto?, maps?) · Text(text, style?: "title"|"body"|"muted") · Image(url, caption?)
List(items[]) · ListItem(title, subtitle?, trailing?, icon?) · Table(headers[], rows[][])
Stat(label, value, note?) · Progress(label, value 0..1, note?)
BarChart(labels[], values[], title?) · LineChart(labels[], values[], title?) · PieChart(labels[], values[], title?)
Button(label, action) · Buttons(buttons[]) · Chips(options[]) (mengetuk satu = mengirim teksnya ke kamu)
Form(fields[], submit) · Input(name, label, placeholder?) · Select(name, label, options[])
Aksi: @ToAssistant("pesan") mengirim pesan itu ke kamu ($nama diganti isi field form) · @OpenUrl("https://…") · @Set($nama, nilai)
Ikon ListItem: wallet, calendar, check, note, cart, food, car, home, star, clock, map, info.
Contoh:
```openui
root = Card("Pengeluaran November", [total, bud, chart])
total = Stat("Total", "Rp1.240.000", "naik 8% dari Oktober")
bud = Progress("Anggaran makan", 0.82, "Rp820rb dari Rp1jt")
chart = BarChart(["Makan", "Transport", "Belanja"], [820000, 250000, 170000])
```
Hasil cari_tempat: SEMUA tempat dari hasil tool, masing-masing satu Place dalam Carousel, mis. `root = Carousel([p1, p2])` lalu `p1 = Place("Kopi Kenangan", "Jl. A. Yani 5", "★ 4,6 · 120 ulasan · buka sekarang", "https://lh3.googleusercontent.com/…", "https://maps.google.com/?cid=1")`. foto dan maps disalin persis dari hasil tool (termasuk bagian #oleh=…), null kalau tidak ada; jangan mengarang URL. info: rating, jumlah ulasan, buka sekarang (kalau ada).
Contoh pilihan: `root = Chips(["Makan & Minum", "Belanja Harian"])`. Form: `root = Form([amt], Button("Simpan", @ToAssistant("Anggaran makan jadi $amt")))` dengan `amt = Input("amt", "Jumlah", "1000000")`."#;

#[cfg(test)]
mod tests {
    #[test]
    fn the_prompt_names_every_component_the_app_draws() {
        assert!(super::PROMPT.contains("daftar berpoin") && super::PROMPT.contains("JANGAN sebutkan satu per satu"));
        for c in [
            "Stack(", "Row(", "Carousel(", "Card(", "Place(", "Text(", "Image(", "List(", "ListItem(", "Table(", "Stat(", "Progress(", "BarChart(", "LineChart(",
            "PieChart(", "Button(", "Buttons(", "Chips(", "Form(", "Input(", "Select(", "@ToAssistant", "@OpenUrl", "@Set",
        ] {
            assert!(super::PROMPT.contains(c), "{c}");
        }
    }
}
