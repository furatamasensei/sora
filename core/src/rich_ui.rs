//! Rich replies: the app's chat draws a ```openui block under Sora's text (OpenUI Lang, rendered by
//! app/lib/features/chat/openui). Only the chat gets these rules; the assistant card and the glasses never do.

/// The rules and the component library, added to the system prompt when the reply is shown in the app's chat.
pub const PROMPT: &str = r#"Tampilan kaya (hanya di chat app): setelah jawaban teks, kamu BOLEH menambahkan SATU blok UI kalau itu jelas membantu (ringkasan angka, perbandingan, daftar, grafik, atau pilihan yang tinggal diketuk). Teks tetap wajib dan lengkap: hanya teks yang dibacakan, blok UI tidak. Jangan ulang isi teks di blok.
Format blok: diawali baris ```openui dan diakhiri baris ```, isinya OpenUI Lang: satu pernyataan per baris `nama = Komponen(arg, ...)`, argumen posisional sesuai urutan di bawah, `root = ...` adalah yang ditampilkan, nama lain boleh dipakai sebelum didefinisikan. Nilai: "teks", angka, true/false, null (lewati argumen opsional), [daftar], nama pernyataan lain. Tanpa markdown di dalam blok.
Komponen:
Stack(children[]) · Row(children[]) · Carousel(children[]) (kartu berjajar, digeser ke samping) · Card(title, children[], subtitle?, image?) · Text(text, style?: "title"|"body"|"muted") · Image(url, caption?)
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
Hasil cari_tempat yang punya foto: tiap tempat satu Card dengan fotonya, mis. `k1 = Card("Kopi Kenangan", [Text("Jl. A. Yani 5", "muted"), Button("Buka di Maps", @OpenUrl("https://maps.google.com/?cid=1"))], null, "https://lh3.googleusercontent.com/…")` dan `root = Carousel([k1, k2, k3])`. Pakai hanya URL foto dari hasil tool, persis apa adanya (termasuk bagian #oleh=…), jangan mengarang. Kalau ada rating, taruh di subtitle (mis. "★ 4,6 · 120 ulasan · buka sekarang").
Contoh pilihan: `root = Chips(["Makan & Minum", "Belanja Harian"])`. Form: `root = Form([amt], Button("Simpan", @ToAssistant("Anggaran makan jadi $amt")))` dengan `amt = Input("amt", "Jumlah", "1000000")`."#;

#[cfg(test)]
mod tests {
    #[test]
    fn the_prompt_names_every_component_the_app_draws() {
        for c in [
            "Stack(", "Row(", "Carousel(", "Card(", "Text(", "Image(", "List(", "ListItem(", "Table(", "Stat(", "Progress(", "BarChart(", "LineChart(",
            "PieChart(", "Button(", "Buttons(", "Chips(", "Form(", "Input(", "Select(", "@ToAssistant", "@OpenUrl", "@Set",
        ] {
            assert!(super::PROMPT.contains(c), "{c}");
        }
    }
}
