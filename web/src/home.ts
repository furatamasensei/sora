// The marketing home page (specs/026-marketing-page): one inline-CSS response per language, no client JS.
export type Lang = "id" | "en";

const PLAY = "https://play.google.com/store/apps/details?id=org.atomiklabs.sora";
const SITE = "https://sorarin.app";

const id = {
  title: "Sora — Asisten pribadi yang mengingat",
  description:
    "Asisten pribadi untuk Android, Windows, macOS dan Linux. Bicara atau ketik: agenda, tugas, catatan, dan keuangan dalam satu percakapan.",
  nav: { features: "Fitur", pricing: "Harga", faq: "FAQ", signIn: "Masuk", cta: "Coba gratis" },
  lang: { label: "Bahasa", id: "Indonesia", en: "English" },
  hero: {
    h1: "Asisten pribadi yang ingat segalanya",
    sub: "Bicara atau ketik: Sora mengurus agenda, tugas, catatan, dan keuanganmu. Tersambung ke Google Kalender, Drive, dan Gmail, dengan rencana dulu sebelum ada yang berubah.",
    play: "Download di Google Play",
    web: "Buka di web",
    note: "Gratis untuk mulai · Tanpa kartu kredit",
    pills: ["Obrolan & suara", "Agenda & tugas", "Catatan & keuangan"],
    phone: {
      live: "Suara aktif",
      user: "Susun anggaran belanja bulan ini dari catatanku.",
      her: "Beres. Ini rencananya dulu, ya.",
      planTitle: "Google Sheets",
      planTag: "Rencana",
      planBody: "Buat “Anggaran Desember” di Drive, isi 3 kategori dari catatan belanja.",
      steps: ["Sheet baru · 3 tab", "12 transaksi terakhir", "Total per kategori"],
      cancel: "Batal",
      confirm: "Konfirmasi",
      voice: "Sudah kusimpan. Mau lihat sekarang?",
      dur: "0:04",
      placeholder: "Tanya Sora…",
      today: "Hari ini",
      todayRows: ["09.00 · Rapat tim", "13.30 · Makan siang"],
      memory: "Sora ingat",
      memoryFact: "Kopi tanpa gula",
    },
  },
  features: [
    {
      kicker: "Obrolan & suara",
      h2: "Bicara atau ketik, jawabannya tetap terasa seperti Sora",
      p: "Panggil kata kunci, lalu ngobrol seperti biasa. Sora hanya menuruti suaramu — setiap perintah dicek dulu dengan suara pemilik — dan menjawab dengan teks yang dibacakan pakai suaranya sendiri.",
      points: ["Kata panggilan “Hai Sora”", "Cek suara pemilik di perangkat", "Jawaban dibacakan, bukan sekadar teks"],
      mock: { q: "Besok aku ada rapat jam berapa?", a: "Rapat tim jam sembilan, lalu makan siang jam setengah dua.", dur: "0:03" },
    },
    {
      kicker: "Agenda & tugas",
      h2: "Agenda dan tugas, akhirnya di satu tempat",
      p: "Google Kalender tersambung dua arah: acara yang kamu buat di Sora muncul di Google, dan sebaliknya. Tugas punya tenggat, sub-tugas, dan pengingat yang datang tepat waktu.",
      points: ["Sinkron dua arah dengan Google Kalender", "Tenggat, sub-tugas, dan pengingat", "Tanya “apa saja hari ini?” lewat suara"],
      mock: {
        days: ["Sen", "Sel", "Rab", "Kam", "Jum"],
        events: [
          { title: "Rapat tim", meta: "09.00–09.45 · Google Meet", tint: "late" },
          { title: "Makan siang", meta: "13.30 · Kantin", tint: "lilac" },
        ],
        todos: [
          { title: "Kirim laporan", due: "Jumat" },
          { title: "Bayar listrik", due: "Hari ini" },
        ],
      },
    },
    {
      kicker: "Catatan & keuangan",
      h2: "Catatan dan uang, rapi tanpa usaha ekstra",
      p: "Simpan catatan dalam folder, tempel gambar, lalu tanya isinya kapan saja. Catat pengeluaran dengan kalimat biasa — Sora merapikannya jadi transaksi, anggaran, dan utang yang jelas.",
      points: ["Folder dan gambar di catatan", "Anggaran, utang, dan kategori otomatis", "Ringkasan bulanan tanpa spreadsheet"],
      mock: { noteTitle: "Ide liburan akhir tahun", noteLines: ["Naik kereta ke Bandung", "Cari penginapan dekat alun-alun"], total: "Rp2.140.000", cats: ["Makan", "Transport", "Belanja"] },
    },
    {
      kicker: "Google Workspace",
      h2: "Sheet, Docs, Drive, dan Gmail — dengan rencana dulu",
      p: "Sora menunjukkan apa yang akan diubah sebelum menyentuh file atau mengirim email. Kamu lihat langkah-langkahnya, lalu pilih Batal atau Konfirmasi. Tidak ada kejutan di inbox atau Drive.",
      points: ["Rencana bertahap sebelum setiap perubahan", "Satu ketukan untuk membatalkan", "Bekerja dari percakapan yang sama"],
      mock: {
        title: "Google Sheets",
        tag: "Rencana",
        body: "Buat “Rencana Desember” di Drive, isi 3 tab dari catatan Belanja.",
        steps: ["Sheet baru · 3 tab", "12 transaksi terakhir", "Total per kategori"],
        cancel: "Batal",
        confirm: "Konfirmasi",
      },
    },
  ],
  extras: {
    h2: "Hal kecil yang bikin betah",
    p: "Detail yang dipakai tiap hari, bukan daftar fitur.",
    items: [
      { title: "Ingat obrolan lama", p: "Sora menyimpan hal penting dari percakapan sebelumnya dan fakta tentangmu, jadi kamu tidak mengulang." },
      { title: "Instruksi sendiri", p: "Atur gaya jawaban, bahasa, dan kebiasaan Sora sekali, berlaku seterusnya." },
      { title: "Otomatisasi terjadwal", p: "Minta Sora mengerjakan rutinitas pada waktu tertentu, tanpa perlu diingatkan." },
      { title: "BYOK", p: "Bawa kunci model sendiri kalau mau, dan pakai penyedia favoritmu." },
    ],
  },
  works: { title: "Jalan di", items: ["Android", "Windows", "macOS", "Linux"], soon: "Web", soonTag: "segera" },
  pricing: {
    kicker: "Harga",
    h2: "Mulai gratis, naik kalau perlu",
    p: "Semua paket ditagih bulanan. Batalkan kapan saja dari Google Play.",
    note: "Harga Pro mengikuti Google Play.",
    tiers: [
      { name: "Free", tag: "Mulai di sini", price: "Gratis", per: "", lead: "Untuk mencoba Sora sehari-hari.", items: ["Model gratis", "30 pesan per hari", "Semua fitur inti"], cta: "Mulai gratis" },
      { name: "Pro", tag: "Paling populer", price: "Rp —", per: "/bulan", lead: "Untuk dipakai tiap hari, tanpa mikir kuota.", items: ["Model pilihan", "Kuota pesan jauh lebih besar", "Suara dan alat lengkap"], cta: "Coba Pro" },
      { name: "Max", tag: "", price: "$100", per: "/bulan", lead: "Untuk pemakaian berat dan banyak otomatisasi.", items: ["Batas tertinggi untuk obrolan", "Otomatisasi tanpa hitung", "Dukungan prioritas"], cta: "Pilih Max" },
      { name: "Ultra", tag: "", price: "$200", per: "/bulan", lead: "Untuk yang ingin akses paling awal.", items: ["Semua di Max", "Kuota paling besar", "Fitur baru lebih dulu"], cta: "Pilih Ultra" },
    ],
  },
  faq: {
    kicker: "FAQ",
    h2: "Yang sering ditanyakan",
    items: [
      { q: "Apakah Sora bisa dipakai gratis?", a: "Bisa. Paket Gratis memakai model gratis dengan 30 pesan sehari, dan semua fitur inti tetap terbuka." },
      { q: "Sora jalan di perangkat apa saja?", a: "Android lewat Google Play, Windows, macOS, dan Linux. Versi web sedang disiapkan." },
      { q: "Apakah Sora selalu mendengarkan?", a: "Tidak. Sora baru bangun setelah kata panggilan, dan perintah hanya dituruti kalau suaranya cocok dengan suara pemilik." },
      { q: "Apa bedanya Pro, Max, dan Ultra?", a: "Ketiganya membuka model pilihan dan kuota yang lebih besar. Max dan Ultra menaikkan batas untuk pemakaian berat dan otomatisasi, Ultra paling tinggi." },
      { q: "Apakah dataku aman?", a: "Percakapan dan data yang kamu simpan dienkripsi di server dan hanya bisa dibuka akunmu. Suara dicek di perangkat sebelum dikirim. Selengkapnya di kebijakan privasi." },
      { q: "Apa itu BYOK?", a: "Bring your own key: kamu bisa memakai kunci model sendiri, misalnya dari penyedia yang sudah kamu langgani." },
      { q: "Bagaimana cara berhenti berlangganan?", a: "Langganan dibeli lewat Google Play dan bisa dibatalkan kapan saja dari akun Google Play-mu." },
      { q: "Bahasa apa saja yang didukung?", a: "Indonesia, Inggris, Jepang, dan Portugis. Sora menjawab dalam bahasa yang kamu pakai." },
    ],
  },
  cta: {
    h2: "Mulai ngobrol dengan Sora hari ini",
    p: "Gratis untuk mulai. Unduh di Android, atau buka lewat web.",
    play: "Download di Google Play",
    web: "Buka di web",
  },
  footer: {
    tagline: "Asisten pribadi yang mengenalmu, di HP dan komputer.",
    product: "Produk",
    more: "Lainnya",
    privacy: "Kebijakan Privasi",
    contact: "Kontak",
    license: "Lisensi",
    language: "Bahasa",
    rights: "© 2026 Atomik Labs. Sora dirilis dengan lisensi AGPL-3.0.",
    switchTo: "English",
  },
};

type Copy = typeof id;

const en: Copy = {
  title: "Sora — The personal assistant that remembers",
  description:
    "A personal assistant for Android, Windows, macOS and Linux. Talk or type: calendar, tasks, notes and money in one conversation.",
  nav: { features: "Features", pricing: "Pricing", faq: "FAQ", signIn: "Sign in", cta: "Try for free" },
  lang: { label: "Language", id: "Indonesia", en: "English" },
  hero: {
    h1: "The personal assistant that remembers",
    sub: "Talk or type: Sora handles your calendar, tasks, notes and money. Connected to Google Calendar, Drive and Gmail, with a plan before anything changes.",
    play: "Download on Google Play",
    web: "Open the web app",
    note: "Free to start · No credit card",
    pills: ["Chat & voice", "Calendar & tasks", "Notes & money"],
    phone: {
      live: "Voice on",
      user: "Put together this month's budget from my notes.",
      her: "Done. Here's the plan first.",
      planTitle: "Google Sheets",
      planTag: "Plan",
      planBody: "Create “December budget” in Drive and fill 3 categories from my shopping note.",
      steps: ["New sheet · 3 tabs", "Last 12 transactions", "Total per category"],
      cancel: "Cancel",
      confirm: "Confirm",
      voice: "Saved it. Want to see it now?",
      dur: "0:04",
      placeholder: "Ask Sora…",
      today: "Today",
      todayRows: ["09.00 · Team meeting", "13.30 · Lunch"],
      memory: "Sora remembers",
      memoryFact: "Coffee, no sugar",
    },
  },
  features: [
    {
      kicker: "Chat & voice",
      h2: "Talk or type — it still sounds like Sora",
      p: "Say the wake word and talk like you would to a friend. Sora only follows your voice — every command is checked against the owner's voiceprint — and answers with text read aloud in her own voice.",
      points: ["“Hey Sora” wake word", "Owner voice check on the device", "Answers read aloud, not just text"],
      mock: { q: "What time is my meeting tomorrow?", a: "Team meeting at nine, lunch at half past one.", dur: "0:03" },
    },
    {
      kicker: "Calendar & tasks",
      h2: "Calendar and to-dos, finally in one place",
      p: "Google Calendar syncs both ways: events you create in Sora show up in Google, and the other way around. Tasks carry due dates, subtasks and reminders that arrive on time.",
      points: ["Two-way Google Calendar sync", "Due dates, subtasks and reminders", "Ask “what's on today?” out loud"],
      mock: {
        days: ["Mon", "Tue", "Wed", "Thu", "Fri"],
        events: [
          { title: "Team meeting", meta: "09.00–09.45 · Google Meet", tint: "late" },
          { title: "Lunch", meta: "13.30 · Cafeteria", tint: "lilac" },
        ],
        todos: [
          { title: "Send the report", due: "Friday" },
          { title: "Pay the power bill", due: "Today" },
        ],
      },
    },
    {
      kicker: "Notes & money",
      h2: "Notes and money, tidy without the extra effort",
      p: "Keep notes in folders, drop in images, and ask about them any time. Log spending in plain sentences — Sora turns it into clear transactions, budgets and debts.",
      points: ["Folders and images in notes", "Budgets, debts and automatic categories", "A monthly summary without a spreadsheet"],
      mock: { noteTitle: "Year-end trip ideas", noteLines: ["Train to Bandung", "Find a stay near the square"], total: "Rp2,140,000", cats: ["Food", "Transport", "Shopping"] },
    },
    {
      kicker: "Google Workspace",
      h2: "Sheets, Docs, Drive and Gmail — with a plan first",
      p: "Sora shows what will change before touching a file or sending an email. You see the steps, then pick Cancel or Confirm. No surprises in your inbox or Drive.",
      points: ["Step-by-step plan before every change", "One tap to cancel", "All in the same conversation"],
      mock: {
        title: "Google Sheets",
        tag: "Plan",
        body: "Create “December plan” in Drive and fill 3 tabs from the shopping note.",
        steps: ["New sheet · 3 tabs", "Last 12 transactions", "Total per category"],
        cancel: "Cancel",
        confirm: "Confirm",
      },
    },
  ],
  extras: {
    h2: "The small things that make it stick",
    p: "Details you use every day, not a feature list.",
    items: [
      { title: "Remembers past chats", p: "Sora keeps what mattered from earlier conversations and facts about you, so you never repeat yourself." },
      { title: "Custom instructions", p: "Set Sora's tone, language and habits once; they hold from then on." },
      { title: "Scheduled automations", p: "Ask Sora to run routines at a set time, without being reminded." },
      { title: "BYOK", p: "Bring your own model key and use the provider you already pay for." },
    ],
  },
  works: { title: "Works on", items: ["Android", "Windows", "macOS", "Linux"], soon: "Web", soonTag: "soon" },
  pricing: {
    kicker: "Pricing",
    h2: "Start free, go bigger when you need it",
    p: "Every tier is billed monthly. Cancel any time from Google Play.",
    note: "Pro's price follows Google Play.",
    tiers: [
      { name: "Free", tag: "Start here", price: "Free", per: "", lead: "To try Sora day to day.", items: ["Free models", "30 messages a day", "Every core feature"], cta: "Start free" },
      { name: "Pro", tag: "Most popular", price: "Rp —", per: "/month", lead: "For every day, without watching the quota.", items: ["Your pick of models", "A much larger message quota", "Voice and every tool"], cta: "Try Pro" },
      { name: "Max", tag: "", price: "$100", per: "/month", lead: "For heavy use and lots of automations.", items: ["The highest chat limits", "Automations without counting", "Priority support"], cta: "Choose Max" },
      { name: "Ultra", tag: "", price: "$200", per: "/month", lead: "For the earliest access.", items: ["Everything in Max", "The largest quota", "New features first"], cta: "Choose Ultra" },
    ],
  },
  faq: {
    kicker: "FAQ",
    h2: "Questions people ask",
    items: [
      { q: "Can I use Sora for free?", a: "Yes. The Free tier uses free models with 30 messages a day, and every core feature stays open." },
      { q: "Which devices does Sora run on?", a: "Android through Google Play, Windows, macOS and Linux. The web version is on its way." },
      { q: "Is Sora always listening?", a: "No. Sora wakes only after the wake word, and commands are followed only when the voice matches the owner's." },
      { q: "What's the difference between Pro, Max and Ultra?", a: "All three unlock chosen models and a bigger quota. Max and Ultra raise the limits for heavy use and automations, Ultra the highest." },
      { q: "Is my data safe?", a: "Conversations and the data you save are encrypted on the server and only your account can open them. Voice is checked on the device before it is sent. More in the privacy policy." },
      { q: "What is BYOK?", a: "Bring your own key: use your own model key, from a provider you already pay for." },
      { q: "How do I cancel?", a: "The subscription is bought through Google Play and can be cancelled any time from your Google Play account." },
      { q: "Which languages are supported?", a: "Indonesian, English, Japanese and Portuguese. Sora answers in the language you use." },
    ],
  },
  cta: {
    h2: "Start talking to Sora today",
    p: "Free to start. Get it on Android, or open it on the web.",
    play: "Download on Google Play",
    web: "Open the web app",
  },
  footer: {
    tagline: "A personal assistant that knows you, on your phone and computer.",
    product: "Product",
    more: "More",
    privacy: "Privacy policy",
    contact: "Contact",
    license: "License",
    language: "Language",
    rights: "© 2026 Atomik Labs. Sora is released under the AGPL-3.0.",
    switchTo: "Indonesia",
  },
};

const copy: Record<Lang, Copy> = { id, en };

const ORB = `<span class="orb" aria-hidden="true"></span>`;

const ICON = {
  chat: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><path d="M4 5h16v11H9l-5 4z"/></svg>`,
  cal: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="3.5" y="5" width="17" height="15" rx="2.5"/><path d="M3.5 9.5h17M8 3v4M16 3v4"/></svg>`,
  wallet: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="3" y="6" width="18" height="13" rx="3"/><path d="M16 12.5h3"/></svg>`,
  play: `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l11-6.5z" fill="currentColor"/></svg>`,
};

const WORK_ICON = [
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><rect x="7" y="2.5" width="10" height="19" rx="2.5"/></svg>`,
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><rect x="2.5" y="4" width="19" height="13" rx="2"/><path d="M9 21h6M12 17v4"/></svg>`,
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><rect x="4" y="4.5" width="16" height="11" rx="2"/><path d="M2 19h20"/></svg>`,
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7.5 9.5 10.5 12l-3 2.5M12.5 15h4"/></svg>`,
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 3 2.5 14 0 17M12 3.5c-2.5 3-2.5 14 0 17"/></svg>`,
];

/// The four waveform bars: heights and delays are presentation, not copy.
const wave = (bars: number) =>
  `<span class="wave" aria-hidden="true">${Array.from({ length: bars }, (_, i) => `<i style="--h:${20 + ((i * 37) % 70)}%;--d:${i % 5}"></i>`).join("")}</span>`;

const pill = (label: string, tint: "o" | "t" | "l", icon: string) =>
  `<li class="pill ${tint}"><i>${icon}</i>${label}</li>`;

const tier = (t: Copy["pricing"]["tiers"][number], index: number, note: string) => {
  const cls = index === 0 ? " start" : index === 1 ? " popular" : "";
  return `<article class="tier${cls}">
  <div class="tier-top"><h3>${t.name}</h3>${t.tag ? `<span class="badge">${t.tag}</span>` : ""}</div>
  <p class="price">${t.price}${t.per ? `<small>${t.per}</small>` : ""}</p>
  <p class="lead">${t.lead}</p>
  <ul>${t.items.map((i) => `<li>${i}</li>`).join("")}</ul>
  <a class="btn${index === 1 ? "" : " ghost"}" href="${PLAY}">${t.cta}</a>
  ${index === 1 ? `<p class="tier-note">${note}</p>` : ""}
</article>`;
};

const vignette = (c: Copy, i: number) => {
  const m = c.features[i].mock as any;
  if (i === 0) {
    return `<div class="vig vig-orange"><div class="mini">
  <div class="mini-head">${ORB}<b>Sora</b><span class="tag">${c.hero.phone.live}</span></div>
  <div class="bub me">${m.q}</div>
  <div class="bub her">${wave(9)}<span class="dur">${m.dur}</span></div>
  <p class="transcript">${m.a}</p>
  <div class="composer">${c.hero.phone.placeholder}<span class="mic" aria-hidden="true"></span></div>
</div></div>`;
  }
  if (i === 1) {
    return `<div class="vig vig-teal"><div class="mini">
  <div class="cal">${m.days.map((d: string, n: number) => `<span${n === 2 ? ` class="on"` : ""}>${d}</span>`).join("")}</div>
  ${m.events.map((e: any) => `<div class="event"><span class="bar ${e.tint}"></span><div><b>${e.title}</b><small>${e.meta}</small></div></div>`).join("")}
  ${m.todos.map((t: any, n: number) => `<div class="todo"><span class="check${n === 1 ? " done" : ""}"></span>${t.title}<small>${t.due}</small></div>`).join("")}
</div></div>`;
  }
  if (i === 2) {
    return `<div class="vig vig-lilac"><div class="mini">
  <div class="note"><div class="note-img" aria-hidden="true"></div><b>${m.noteTitle}</b>${m.noteLines.map((l: string) => `<small>${l}</small>`).join("")}</div>
  <div class="money">
    <div class="money-head"><span>${m.cats[0]} · ${m.cats[1]} · ${m.cats[2]}</span><b>${m.total}</b></div>
    <div class="bars" aria-hidden="true"><i style="--h:42%"></i><i style="--h:68%"></i><i style="--h:100%"></i><i style="--h:54%"></i></div>
  </div>
</div></div>`;
  }
  return `<div class="vig vig-plum"><div class="mini plan-mini">
  <div class="plan-head"><span class="g-tile">G</span><b>${m.title}</b><span class="tag">${m.tag}</span></div>
  <p>${m.body}</p>
  <ul class="steps">${m.steps.map((s: string) => `<li>${s}</li>`).join("")}</ul>
  <div class="plan-actions"><span class="btn sm ghost">${m.cancel}</span><span class="btn sm">${m.confirm}</span></div>
  <p class="plan-note">${c.features[3].points[1]}</p>
</div></div>`;
};

export const home = (lang: Lang): string => {
  const c = copy[lang];
  const p = c.hero.phone;
  const alt = lang === "id" ? "en" : "id";
  const href = lang === "id" ? "/en" : "/";
  const url = lang === "id" ? `${SITE}/` : `${SITE}/en`;
  const tints = ["o", "t", "l"] as const;
  const icons = [ICON.chat, ICON.cal, ICON.wallet];
  const tints4 = ["orange", "teal", "lilac", "plum"] as const;

  return `<!doctype html>
<html lang="${lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${c.title}</title>
<meta name="description" content="${c.description}">
<meta name="theme-color" content="#ffffff">
<meta name="color-scheme" content="light">
<link rel="canonical" href="${url}">
<link rel="alternate" hreflang="${lang}" href="${url}">
<link rel="alternate" hreflang="${alt}" href="${lang === "id" ? `${SITE}/en` : `${SITE}/`}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Sora">
<meta property="og:title" content="${c.title}">
<meta property="og:description" content="${c.description}">
<meta property="og:url" content="${url}">
<meta property="og:locale" content="${lang === "id" ? "id_ID" : "en_US"}">
<meta property="og:locale:alternate" content="${lang === "id" ? "en_US" : "id_ID"}">
<meta name="twitter:card" content="summary">
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Cdefs%3E%3CradialGradient id='g' cx='34%25' cy='28%25' r='72%25'%3E%3Cstop offset='0' stop-color='%23f7d3b6'/%3E%3Cstop offset='.55' stop-color='%23c095e6'/%3E%3Cstop offset='1' stop-color='%234b47cf'/%3E%3C/radialGradient%3E%3C/defs%3E%3Crect width='32' height='32' rx='9' fill='url(%23g)'/%3E%3C/svg%3E">
<link rel="preconnect" href="https://api.fontshare.com">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://api.fontshare.com/v2/css?f[]=satoshi@500,700&display=swap">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&display=swap">
<style>
  :root {
    color-scheme: light;
    --ink: #0a0a0a; --ink-2: #3d3d3d; --muted: #666; --line: #e6e6e6; --line-soft: #f1f1f1;
    --bg: #fff; --paper: #fafafa;
    --orange: #ec8434; --teal: #86c1a1; --lilac: #c095e6; --plum: #aa65a0;
    --display: "Satoshi", "Inter", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
    --body: "Inter", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  }
  *, *::before, *::after { box-sizing: border-box; }
  html { scroll-behavior: smooth; }
  body { margin: 0; background: var(--bg); color: var(--ink); font: 16px/1.55 var(--body); -webkit-font-smoothing: antialiased; }
  h1, h2, h3 { font-family: var(--display); font-weight: 500; letter-spacing: -.02em; margin: 0; }
  p { margin: 0; }
  a { color: inherit; text-decoration: none; }
  svg { display: block; }
  ul { margin: 0; padding: 0; list-style: none; }
  [id] { scroll-margin-top: 80px; }
  :focus-visible { outline: 2px solid var(--ink); outline-offset: 3px; border-radius: 4px; }
  .skip { position: absolute; left: 12px; top: -60px; z-index: 100; background: #fff; border: 1px solid var(--ink); border-radius: 8px; padding: 10px 16px; font-size: 14px; }
  .skip:focus { top: 12px; }
  .wrap { max-width: 1120px; margin: 0 auto; padding: 0 24px; }
  .orb { display: inline-block; width: 22px; height: 22px; border-radius: 50%; background: radial-gradient(circle at 32% 28%, #f7d3b6, #c095e6 55%, #4b47cf); box-shadow: inset 0 0 0 1px rgba(255,255,255,.25); }

  /* nav */
  .nav { position: sticky; top: 0; z-index: 50; background: rgba(255,255,255,.88); backdrop-filter: blur(12px); border-bottom: 1px solid var(--line-soft); }
  .nav-inner { display: flex; align-items: center; gap: 26px; min-height: 64px; flex-wrap: wrap; }
  .brand { display: inline-flex; align-items: center; gap: 9px; font-family: var(--display); font-weight: 700; font-size: 19px; letter-spacing: -.02em; }
  .nav-links { display: flex; gap: 24px; font-size: 14px; color: var(--ink-2); }
  .nav-links a:hover, .foot a:hover { text-decoration: underline; text-underline-offset: 3px; }
  .nav-right { margin-left: auto; display: flex; align-items: center; gap: 18px; }
  .signin { font-size: 14px; color: var(--ink-2); }
  .lang-switch { display: flex; align-items: center; gap: 6px; font-size: 12px; color: var(--muted); }
  .lang-switch a[aria-current] { color: var(--ink); font-weight: 600; }
  .btn { display: inline-flex; align-items: center; justify-content: center; gap: 8px; min-height: 44px; padding: 0 20px; border-radius: 999px; background: var(--ink); color: #fff; border: 1px solid var(--ink); font-size: 15px; font-weight: 500; font-family: var(--body); transition: background .15s, border-color .15s; }
  .btn:hover { background: #262626; border-color: #262626; }
  .btn svg { width: 15px; height: 15px; }
  .btn.ghost { background: #fff; color: var(--ink); border-color: var(--line); }
  .btn.ghost:hover { background: var(--paper); border-color: #ccc; }
  .btn.sm { min-height: 32px; padding: 0 13px; font-size: 12.5px; }
  .btn.white { background: #fff; color: var(--ink); border-color: #fff; }
  .btn.white:hover { background: #ececec; border-color: #ececec; }
  .btn.w-ghost { background: transparent; color: #fff; border-color: rgba(255,255,255,.35); }
  .btn.w-ghost:hover { background: rgba(255,255,255,.08); border-color: rgba(255,255,255,.55); }
  .nav .btn { min-height: 38px; padding: 0 16px; font-size: 14px; }

  /* hero */
  .hero { position: relative; overflow: hidden; padding: 66px 0 0; text-align: center; }
  .hero::before { content: ""; position: absolute; inset: 0; background-image: linear-gradient(to right, var(--line-soft) 1px, transparent 1px), linear-gradient(to bottom, var(--line-soft) 1px, transparent 1px); background-size: 64px 64px; -webkit-mask-image: radial-gradient(ellipse 68% 52% at 50% 18%, #000 25%, transparent 72%); mask-image: radial-gradient(ellipse 68% 52% at 50% 18%, #000 25%, transparent 72%); pointer-events: none; }
  .hero > * { position: relative; }
  .hero h1 { font-size: clamp(2.2rem, 1.1rem + 3.3vw, 3.35rem); line-height: 1.06; text-wrap: balance; margin: 0 auto; }
  .sub { margin: 20px auto 0; max-width: 640px; font-size: clamp(1rem, .95rem + .3vw, 1.15rem); line-height: 1.6; color: var(--muted); text-wrap: pretty; }
  .ctas { display: flex; flex-wrap: wrap; gap: 12px; justify-content: center; margin-top: 28px; }
  .hero .note { margin-top: 14px; font-size: 13px; color: var(--muted); }
  .pills { display: flex; flex-wrap: wrap; gap: 10px; justify-content: center; margin-top: 34px; }
  .pill { display: inline-flex; align-items: center; gap: 8px; background: #fff; border: 1px solid var(--line); border-radius: 11px; padding: 6px 14px 6px 7px; font-size: 14px; font-weight: 500; box-shadow: 0 1px 2px rgba(0,0,0,.03); }
  .pill i { display: grid; place-items: center; width: 22px; height: 22px; border-radius: 6px; color: #fff; }
  .pill svg { width: 13px; height: 13px; }
  .pill.o i { background: var(--orange); }
  .pill.t i { background: #4f9b75; }
  .pill.l i { background: #9767c6; }

  .stage { position: relative; margin: 54px auto 0; max-width: 1040px; padding: 46px 24px 0; border-radius: 28px 28px 0 0; border: 1px solid var(--line-soft); border-bottom: 0; background: radial-gradient(60% 45% at 50% 0%, rgba(192,149,230,.14), transparent 70%), linear-gradient(180deg, #f8f8f9, #fdfdfe 70%, #fff); }
  .phone { position: relative; width: min(332px, 100%); margin: 0 auto; padding: 10px 12px 14px; color: #f1f1f3; background: #0d0d0f; border: 9px solid #151517; border-radius: 42px; box-shadow: 0 30px 60px -32px rgba(0,0,0,.5); }
  .notch { width: 84px; height: 5px; border-radius: 99px; background: #2b2b30; margin: 2px auto 10px; }
  .phone-head { display: flex; align-items: center; gap: 8px; padding: 0 2px 11px; border-bottom: 1px solid #1f1f24; font-size: 13px; font-weight: 600; }
  .phone-head .orb { width: 20px; height: 20px; }
  .live { margin-left: auto; display: inline-flex; align-items: center; gap: 5px; font-size: 11px; font-weight: 400; color: #8d8d95; }
  .live::before { content: ""; width: 6px; height: 6px; border-radius: 50%; background: #6fbf94; }
  .thread { display: flex; flex-direction: column; gap: 9px; padding: 14px 0 10px; font-size: 12.5px; line-height: 1.45; }
  .bub { max-width: 90%; padding: 9px 12px; border-radius: 14px; }
  .bub.me { align-self: flex-end; background: #26262b; border-bottom-right-radius: 5px; }
  .bub.her { align-self: flex-start; display: flex; align-items: center; gap: 8px; background: #17171b; border: 1px solid #27272c; border-bottom-left-radius: 5px; }
  .dur { font-size: 11px; color: #8d8d95; }
  .plan-mini { margin-top: 2px; background: #17171b; border: 1px solid #2b2b31; border-radius: 14px; padding: 11px; }
  .plan-head { display: flex; align-items: center; gap: 7px; font-size: 12px; }
  .g-tile { display: grid; place-items: center; width: 20px; height: 20px; border-radius: 5px; background: #fff; color: #3c8f5a; font-family: var(--display); font-weight: 700; font-size: 12px; }
  .tag { margin-left: auto; font-size: 10px; font-weight: 500; color: #b9b9c0; border: 1px solid #333338; border-radius: 99px; padding: 2px 7px; }
  .plan-mini p { font-size: 12px; color: #c9c9cf; margin-top: 9px; line-height: 1.45; }
  .steps { margin-top: 9px; display: grid; gap: 5px; font-size: 11.5px; color: #a9a9b0; }
  .steps li { display: flex; gap: 7px; align-items: baseline; }
  .steps li::before { content: ""; flex: none; width: 4px; height: 4px; border-radius: 50%; background: var(--orange); }
  .plan-actions { display: flex; gap: 7px; margin-top: 11px; }
  .plan-mini .btn { flex: 1; }
  .plan-mini .btn.ghost { background: transparent; border-color: #333338; color: #d5d5da; }
  .plan-mini .btn.ghost:hover { background: #222227; border-color: #3d3d43; }
  .plan-note { font-size: 10.5px !important; color: #7d7d85 !important; margin-top: 9px !important; }
  .composer { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: 4px; padding: 10px 10px 10px 14px; border-radius: 999px; background: #1a1a1e; border: 1px solid #292930; font-size: 12px; color: #85858d; }
  .mic { width: 26px; height: 26px; border-radius: 50%; background: #f2f2f4; position: relative; flex: none; }
  .mic::after { content: ""; position: absolute; left: 50%; top: 50%; width: 8px; height: 11px; border-radius: 5px; border: 1.6px solid #17171b; transform: translate(-50%, -55%); }
  .wave { display: inline-flex; align-items: center; gap: 2px; height: 16px; }
  .wave i { width: 2px; height: var(--h, 40%); border-radius: 2px; background: currentColor; animation: pulse 1.1s ease-in-out infinite; animation-delay: calc(var(--d, 0) * .1s); }
  @keyframes pulse { 50% { transform: scaleY(.45); } }
  .float { position: absolute; background: #fff; border: 1px solid var(--line); border-radius: 14px; padding: 12px 14px; box-shadow: 0 18px 40px -22px rgba(0,0,0,.3); text-align: left; font-size: 12.5px; }
  .float b { display: block; font-size: 11px; font-weight: 600; text-transform: uppercase; letter-spacing: .07em; color: var(--muted); margin-bottom: 7px; }
  .float span { display: block; color: var(--ink-2); line-height: 1.7; }
  .float.a { left: 15%; top: 32%; }
  .float.b { right: 13%; bottom: 18%; }
  .float.b span { display: inline-flex; align-items: center; gap: 7px; }
  .float.b span::before { content: ""; width: 7px; height: 7px; border-radius: 50%; background: var(--lilac); }

  /* features */
  .features { margin-top: 8px; }
  .feature { display: grid; grid-template-columns: 1fr 1.05fr; gap: 64px; align-items: center; padding: 74px 0; border-top: 1px solid var(--line-soft); }
  .feature.flip .f-copy { order: 2; }
  .kicker { display: inline-flex; align-items: center; gap: 8px; font-size: 12px; font-weight: 600; letter-spacing: .1em; text-transform: uppercase; color: #5a5a5a; margin-bottom: 14px; }
  .kicker::before { content: ""; width: 8px; height: 8px; border-radius: 2px; background: var(--accent); }
  .feature h2 { font-size: clamp(1.55rem, 1.2rem + 1.4vw, 2.15rem); line-height: 1.14; text-wrap: balance; }
  .feature p { margin-top: 14px; color: var(--muted); font-size: 16.5px; max-width: 48ch; }
  .points { margin-top: 20px; display: grid; gap: 9px; font-size: 14.5px; color: var(--ink-2); }
  .points li { display: flex; gap: 10px; }
  .points li::before { content: ""; flex: none; width: 6px; height: 6px; border-radius: 50%; background: var(--accent); margin-top: 9px; }

  .vig { background: linear-gradient(180deg, #fbfbfc, #f6f6f7); border: 1px solid var(--line); border-radius: 20px; min-height: 344px; padding: 22px; display: grid; place-items: center; }
  .mini { width: 100%; max-width: 356px; background: #fff; border: 1px solid var(--line); border-radius: 16px; padding: 14px; box-shadow: 0 22px 44px -34px rgba(0,0,0,.4); font-size: 12.5px; }
  .mini-head { display: flex; align-items: center; gap: 7px; font-size: 12.5px; font-weight: 600; padding-bottom: 10px; border-bottom: 1px solid var(--line-soft); margin-bottom: 10px; }
  .mini-head .orb { width: 18px; height: 18px; }
  .mini-head .tag, .money .tag { color: var(--muted); border-color: var(--line); }
  .mini .bub { background: #f5f5f6; color: var(--ink); border: 0; max-width: 94%; }
  .mini .bub.me { background: #111; color: #fff; }
  .mini .bub.her { background: #f5f5f6; color: #333; }
  .mini .composer { background: #f5f5f6; border-color: var(--line); color: #8a8a90; margin-top: 10px; }
  .mini .mic { background: #111; }
  .mini .mic::after { border-color: #fff; }
  .transcript { margin-top: 9px; font-size: 11.5px; color: var(--muted); font-style: italic; }

  .cal { display: flex; justify-content: space-between; gap: 4px; font-size: 11px; color: var(--muted); margin-bottom: 12px; }
  .cal span { flex: 1; text-align: center; padding: 6px 0; border-radius: 8px; }
  .cal .on { background: #111; color: #fff; font-weight: 600; }
  .event { display: flex; gap: 10px; align-items: center; padding: 9px 0; border-top: 1px solid var(--line-soft); }
  .event b { display: block; font-size: 12.5px; font-weight: 600; }
  .event small { color: var(--muted); font-size: 11px; }
  .bar { width: 3px; height: 28px; border-radius: 3px; flex: none; }
  .bar.late { background: var(--orange); }
  .bar.lilac { background: var(--lilac); }
  .todo { display: flex; align-items: center; gap: 9px; padding: 9px 0; border-top: 1px solid var(--line-soft); font-size: 12.5px; }
  .todo small { margin-left: auto; font-size: 10.5px; color: var(--muted); }
  .check { width: 14px; height: 14px; border-radius: 4px; border: 1.4px solid #c9c9cf; flex: none; }
  .check.done { background: #4f9b75; border-color: #4f9b75; position: relative; }
  .check.done::after { content: ""; position: absolute; left: 3px; top: 0; width: 5px; height: 9px; border: solid #fff; border-width: 0 1.6px 1.6px 0; transform: rotate(40deg); }

  .note { padding: 12px; border: 1px solid var(--line-soft); border-radius: 12px; background: #fcfcfc; }
  .note-img { height: 62px; border-radius: 8px; margin-bottom: 10px; background: radial-gradient(120% 120% at 20% 10%, #f3dcc9, #d9c3ef 55%, #b9b3e8); }
  .note b { display: block; font-size: 12.5px; margin-bottom: 5px; }
  .note small { display: block; color: var(--muted); font-size: 11px; line-height: 1.7; }
  .money { margin-top: 12px; padding: 11px 12px; border: 1px solid var(--line-soft); border-radius: 12px; }
  .money-head { display: flex; align-items: baseline; justify-content: space-between; gap: 8px; font-size: 10.5px; color: var(--muted); }
  .money-head b { font-family: var(--display); font-size: 16px; color: var(--ink); letter-spacing: -.02em; }
  .bars { display: flex; align-items: flex-end; gap: 6px; height: 48px; margin-top: 9px; }
  .bars i { flex: 1; height: var(--h); border-radius: 4px 4px 2px 2px; background: #e7dff2; }
  .bars i:nth-child(2) { background: var(--lilac); }
  .bars i:nth-child(3) { background: #8f66bd; }
  .bars i:nth-child(4) { background: #dccfee; }

  .plan-mini .g-tile { background: #f4f4f5; }
  .vig-plum .mini { max-width: 372px; }
  .vig-plum .plan-head { color: var(--ink); }
  .vig-plum .plan-mini { background: #fff; border-color: var(--line); }
  .vig-plum .plan-mini p { color: var(--muted); }
  .vig-plum .steps { color: #555; }
  .vig-plum .plan-actions .btn.ghost { background: #fff; border-color: var(--line); color: var(--ink); }
  .vig-plum .plan-actions .btn { flex: 1; }
  .vig-plum .plan-actions { margin-top: 14px; }

  /* extras */
  .extras { padding: 84px 0; border-top: 1px solid var(--line-soft); }
  .extras-head { max-width: 540px; margin-bottom: 34px; }
  .extras h2 { font-size: clamp(1.55rem, 1.2rem + 1.4vw, 2.05rem); line-height: 1.15; text-wrap: balance; }
  .extras-head p { color: var(--muted); margin-top: 10px; }
  .bento { display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
  .card { border: 1px solid var(--line); border-radius: 14px; padding: 18px; background: #fff; }
  .card .dot { display: block; width: 8px; height: 8px; border-radius: 2px; margin-bottom: 14px; }
  .card h3 { font-family: var(--body); font-size: 14.5px; font-weight: 600; letter-spacing: 0; }
  .card p { margin-top: 6px; font-size: 13.5px; color: var(--muted); }

  /* works */
  .works { border-top: 1px solid var(--line-soft); border-bottom: 1px solid var(--line-soft); background: var(--paper); padding: 34px 0; }
  .works-inner { display: flex; flex-wrap: wrap; align-items: center; justify-content: center; gap: 14px 34px; }
  .works b { font-size: 12.5px; font-weight: 500; color: var(--muted); letter-spacing: .04em; text-transform: uppercase; }
  .work { display: inline-flex; align-items: center; gap: 8px; font-size: 14px; font-weight: 500; color: var(--ink-2); }
  .work svg { width: 17px; height: 17px; color: #6a6a70; }
  .soon { font-size: 10.5px; font-weight: 500; color: var(--muted); border: 1px solid var(--line); background: #fff; border-radius: 99px; padding: 1px 7px; }

  /* pricing */
  .pricing { padding: 84px 0; }
  .sec-head { text-align: center; max-width: 600px; margin: 0 auto 38px; }
  .sec-head h2 { font-size: clamp(1.7rem, 1.3rem + 1.6vw, 2.4rem); line-height: 1.1; text-wrap: balance; }
  .sec-head p { margin-top: 12px; color: var(--muted); }
  .tiers { display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
  .tier { display: flex; flex-direction: column; border: 1px solid var(--line); border-radius: 16px; padding: 20px; background: #fff; }
  .tier.start { background: var(--paper); }
  .tier.popular { border-color: var(--ink); box-shadow: 0 26px 50px -34px rgba(0,0,0,.45); }
  .tier-top { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-height: 24px; }
  .tier h3 { font-family: var(--body); font-size: 15px; font-weight: 600; letter-spacing: 0; }
  .badge { font-size: 10.5px; font-weight: 600; color: #fff; background: var(--ink); border-radius: 99px; padding: 3px 8px; white-space: nowrap; }
  .tier.start .badge { background: #f6e2d0; color: #7a3d09; }
  .price { display: flex; align-items: baseline; gap: 4px; margin: 14px 0 6px; font-family: var(--display); font-size: 30px; letter-spacing: -.02em; line-height: 1.1; }
  .price small { font-family: var(--body); font-size: 12px; font-weight: 400; color: var(--muted); letter-spacing: 0; }
  .tier .lead { font-size: 12.5px; color: var(--muted); min-height: 38px; }
  .tier ul { display: grid; gap: 8px; margin: 16px 0 20px; font-size: 13px; color: var(--ink-2); }
  .tier li { display: flex; gap: 8px; }
  .tier li::before { content: "✓"; flex: none; font-size: 11px; color: #4f9b75; margin-top: 2px; }
  .tier .btn { margin-top: auto; width: 100%; min-height: 38px; padding: 0 10px; font-size: 13.5px; }
  .tier-note { margin-top: 9px; font-size: 11px; color: var(--muted); text-align: center; }

  /* faq */
  .faq { padding: 0 0 84px; }
  .faq-list { max-width: 760px; margin: 0 auto; border-top: 1px solid var(--line); }
  .faq details { border-bottom: 1px solid var(--line); }
  .faq summary { list-style: none; cursor: pointer; padding: 18px 34px 18px 2px; position: relative; font-size: 15.5px; font-weight: 500; }
  .faq summary::-webkit-details-marker { display: none; }
  .faq summary::after { content: "+"; position: absolute; right: 4px; top: 50%; transform: translateY(-52%); font-size: 20px; font-weight: 400; color: var(--muted); transition: transform .15s; }
  .faq details[open] summary::after { transform: translateY(-52%) rotate(45deg); }
  .faq details p { padding: 0 34px 20px 2px; color: var(--muted); font-size: 14.5px; max-width: 64ch; }

  /* cta */
  .cta { padding: 0 0 76px; }
  .cta-box { position: relative; overflow: hidden; background: #0b0b0c; color: #fff; border-radius: 24px; padding: 64px 32px; text-align: center; }
  .cta-box::before { content: ""; position: absolute; left: 50%; top: -320px; width: 560px; height: 560px; transform: translateX(-50%); background: radial-gradient(circle, rgba(192,149,230,.38), transparent 65%); }
  .cta-box > * { position: relative; }
  .cta-box h2 { font-size: clamp(1.7rem, 1.3rem + 1.6vw, 2.3rem); line-height: 1.12; text-wrap: balance; }
  .cta-box p { margin: 14px auto 0; max-width: 50ch; color: #b8b8bf; }
  .cta-box .ctas { margin-top: 26px; }
  .cta-box :focus-visible { outline-color: #fff; }

  /* footer */
  .footer { border-top: 1px solid var(--line); padding: 46px 0 30px; font-size: 14px; }
  .foot-grid { display: grid; grid-template-columns: 1.7fr repeat(3, 1fr); gap: 32px; }
  .foot-brand p { margin-top: 10px; font-size: 13px; color: var(--muted); max-width: 30ch; }
  .foot h4 { margin: 0 0 12px; font-size: 11.5px; font-weight: 600; letter-spacing: .08em; text-transform: uppercase; color: var(--muted); }
  .foot ul { display: grid; gap: 9px; color: var(--ink-2); font-size: 13.5px; }
  .foot-bottom { margin-top: 36px; padding-top: 18px; border-top: 1px solid var(--line-soft); display: flex; flex-wrap: wrap; gap: 6px 20px; justify-content: space-between; font-size: 12.5px; color: var(--muted); }

  @media (max-width: 980px) {
    .feature { grid-template-columns: 1fr; gap: 30px; padding: 56px 0; }
    .feature.flip .f-copy { order: 0; }
    .feature p { max-width: none; }
    .tiers { grid-template-columns: repeat(2, 1fr); }
    .bento { grid-template-columns: repeat(2, 1fr); }
    .float { display: none; }
    .foot-grid { grid-template-columns: 1fr 1fr; gap: 28px; }
  }
  @media (max-width: 720px) {
    .nav-inner { gap: 8px 14px; padding: 10px 24px; }
    .nav-links { order: 3; width: 100%; justify-content: space-between; font-size: 13px; padding-bottom: 2px; }
    .nav-right { gap: 10px; }
    .hero { padding-top: 46px; }
    .stage { margin-top: 38px; padding: 30px 14px 0; border-radius: 20px 20px 0 0; }
    .vig { min-height: 0; padding: 18px; }
  }
  @media (max-width: 620px) {
    .tiers { grid-template-columns: 1fr; }
    .bento { grid-template-columns: 1fr; }
    .cta-box { padding: 44px 20px; }
    .foot-grid { grid-template-columns: 1fr; }
    .extras, .pricing { padding: 60px 0; }
    .faq { padding-bottom: 60px; }
  }
  @media (prefers-reduced-motion: reduce) {
    html { scroll-behavior: auto; }
    *, *::before, *::after { animation: none !important; transition: none !important; }
  }
</style>
</head>
<body>
<a class="skip" href="#main">${lang === "id" ? "Lewati ke konten" : "Skip to content"}</a>

<header class="nav">
  <div class="wrap nav-inner">
    <a class="brand" href="${lang === "id" ? "/" : "/en"}">${ORB}Sora</a>
    <nav class="nav-links" aria-label="${lang === "id" ? "Utama" : "Main"}">
      <a href="#fitur">${c.nav.features}</a>
      <a href="#harga">${c.nav.pricing}</a>
      <a href="#faq">${c.nav.faq}</a>
    </nav>
    <div class="nav-right">
      <a class="signin" href="/app">${c.nav.signIn}</a>
      <a class="btn" href="${PLAY}">${c.nav.cta}</a>
      <span class="lang-switch" aria-label="${c.lang.label}"><a href="${lang === "id" ? "/" : "/en"}" aria-current="page">${lang === "id" ? "ID" : "EN"}</a><span aria-hidden="true">/</span><a href="${href}" hreflang="${alt}" lang="${alt}">${lang === "id" ? "EN" : "ID"}</a></span>
    </div>
  </div>
</header>

<main id="main">
  <section class="hero wrap" aria-labelledby="hero-title">
    <h1 id="hero-title">${c.hero.h1}</h1>
    <p class="sub">${c.hero.sub}</p>
    <div class="ctas">
      <a class="btn" href="${PLAY}">${ICON.play}${c.hero.play}</a>
      <a class="btn ghost" href="/app">${c.hero.web}</a>
    </div>
    <p class="note">${c.hero.note}</p>
    <ul class="pills">${c.hero.pills.map((l, i) => pill(l, tints[i], icons[i])).join("")}</ul>
  </section>

  <div class="stage wrap" aria-hidden="true">
    <div class="phone">
      <div class="notch"></div>
      <div class="phone-head">${ORB}Sora<span class="live">${p.live}</span></div>
      <div class="thread">
        <div class="bub me">${p.user}</div>
        <div class="bub her">${p.her}</div>
        <div class="plan-mini">
          <div class="plan-head"><span class="g-tile">G</span>${p.planTitle}<span class="tag">${p.planTag}</span></div>
          <p>${p.planBody}</p>
          <ul class="steps">${p.steps.map((s) => `<li>${s}</li>`).join("")}</ul>
          <div class="plan-actions"><span class="btn sm ghost">${p.cancel}</span><span class="btn sm">${p.confirm}</span></div>
        </div>
        <div class="bub her">${wave(10)}<span class="dur">${p.dur}</span></div>
        <p class="transcript">${p.voice}</p>
      </div>
      <div class="composer">${p.placeholder}<span class="mic"></span></div>
    </div>
    <div class="float a"><b>${p.today}</b>${p.todayRows.map((r) => `<span>${r}</span>`).join("")}</div>
    <div class="float b"><b>${p.memory}</b><span>${p.memoryFact}</span></div>
  </div>

  <div id="fitur" class="features wrap">
    ${c.features
      .map(
        (f, i) => `<section class="feature${i % 2 ? " flip" : ""}" style="--accent: var(--${tints4[i]})" aria-labelledby="f${i}">
      <div class="f-copy">
        <p class="kicker">${f.kicker}</p>
        <h2 id="f${i}">${f.h2}</h2>
        <p>${f.p}</p>
        <ul class="points">${f.points.map((x) => `<li>${x}</li>`).join("")}</ul>
      </div>
      ${vignette(c, i)}
    </section>`,
      )
      .join("")}
  </div>

  <section class="extras wrap" aria-labelledby="extras-title">
    <div class="extras-head">
      <h2 id="extras-title">${c.extras.h2}</h2>
      <p>${c.extras.p}</p>
    </div>
    <div class="bento">
      ${c.extras.items
        .map((x, i) => `<div class="card"><span class="dot" style="background: var(--${tints4[i]})"></span><h3>${x.title}</h3><p>${x.p}</p></div>`)
        .join("")}
    </div>
  </section>

  <section class="works" aria-label="${c.works.title}">
    <div class="wrap works-inner">
      <b>${c.works.title}</b>
      ${c.works.items.map((w, i) => `<span class="work">${WORK_ICON[i]}${w}</span>`).join("")}
      <span class="work">${WORK_ICON[4]}${c.works.soon}<span class="soon">${c.works.soonTag}</span></span>
    </div>
  </section>

  <section id="harga" class="pricing wrap" aria-labelledby="pricing-title">
    <div class="sec-head">
      <p class="kicker" style="--accent: var(--orange)">${c.pricing.kicker}</p>
      <h2 id="pricing-title">${c.pricing.h2}</h2>
      <p>${c.pricing.p}</p>
    </div>
    <div class="tiers">
      ${c.pricing.tiers.map((t, i) => tier(t, i, c.pricing.note)).join("")}
    </div>
  </section>

  <section id="faq" class="faq wrap" aria-labelledby="faq-title">
    <div class="sec-head">
      <p class="kicker" style="--accent: var(--teal)">${c.faq.kicker}</p>
      <h2 id="faq-title">${c.faq.h2}</h2>
    </div>
    <div class="faq-list">
      ${c.faq.items.map((f) => `<details><summary>${f.q}</summary><p>${f.a}</p></details>`).join("")}
    </div>
  </section>

  <section class="cta wrap" aria-labelledby="cta-title">
    <div class="cta-box">
      <h2 id="cta-title">${c.cta.h2}</h2>
      <p>${c.cta.p}</p>
      <div class="ctas">
        <a class="btn white" href="${PLAY}">${ICON.play}${c.cta.play}</a>
        <a class="btn w-ghost" href="/app">${c.cta.web}</a>
      </div>
    </div>
  </section>
</main>

<footer class="footer">
  <div class="wrap">
    <div class="foot-grid">
      <div class="foot-brand">
        <a class="brand" href="${lang === "id" ? "/" : "/en"}">${ORB}Sora</a>
        <p>${c.footer.tagline}</p>
      </div>
      <div class="foot">
        <h4>${c.footer.product}</h4>
        <ul>
          <li><a href="#fitur">${c.nav.features}</a></li>
          <li><a href="#harga">${c.nav.pricing}</a></li>
          <li><a href="#faq">${c.nav.faq}</a></li>
        </ul>
      </div>
      <div class="foot">
        <h4>${c.footer.more}</h4>
        <ul>
          <li><a href="/privacy">${c.footer.privacy}</a></li>
          <li><a href="mailto:support@sorarin.app">${c.footer.contact}</a></li>
          <li><a href="https://www.gnu.org/licenses/agpl-3.0.html" rel="license noopener">AGPL-3.0</a></li>
        </ul>
      </div>
      <div class="foot">
        <h4>${c.footer.language}</h4>
        <ul>
          <li><a href="/" ${lang === "id" ? `aria-current="page"` : ""} lang="id">Indonesia</a></li>
          <li><a href="/en" ${lang === "en" ? `aria-current="page"` : ""} lang="en">English</a></li>
        </ul>
      </div>
    </div>
    <div class="foot-bottom">
      <span>${c.footer.rights}</span>
      <span><a href="mailto:support@sorarin.app">support@sorarin.app</a></span>
    </div>
  </div>
</footer>
</body>
</html>`;
};

export { copy as copyForTest };