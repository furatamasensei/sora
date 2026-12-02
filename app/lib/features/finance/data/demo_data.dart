// l10n-ignore: sample records' shop names and notes are content the user would have written, not app text.
// Example records for looking at the dashboard in a debug build: four months of a plausible Indonesian budget
// (salary, rent, bills, subscriptions, daily food, rides, coffee, shopping, a receipt). Shown only, never saved.
import 'dart:math';

import 'txn.dart';

FinData demoFinance(DateTime now) {
  final rnd = Random(7);
  final txns = <String, Txn>{};
  var n = 0;
  final today = DateTime(now.year, now.month, now.day);
  String ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  void add(
    DateTime d,
    String type,
    int amount,
    String cat, {
    String? merchant,
    String? note,
    bool? need,
    String? method,
    String src = 'manual',
    List<String> tags = const [],
    List<TxnItem> items = const [],
  }) {
    if (d.isAfter(today)) return;
    txns['demo${n++}'] = Txn(
      type: type,
      amount: amount,
      cat: cat,
      at: ymd(d),
      merchant: merchant,
      note: note,
      need: type == 'in' ? null : need,
      method: method,
      src: src,
      tags: tags,
      items: items,
    );
  }

  int around(int base, double spread) => ((base * (1 + (rnd.nextDouble() * 2 - 1) * spread)) / 500).round() * 500;
  T pick<T>(List<T> l) => l[rnd.nextInt(l.length)];

  for (var back = 3; back >= 0; back--) {
    final m = DateTime(today.year, today.month - back);
    final days = DateTime(m.year, m.month + 1, 0).day;
    DateTime on(int day) => DateTime(m.year, m.month, day.clamp(1, days));

    add(on(1), 'in', 12500000, 'Gaji', merchant: 'PT Sinar Teknologi', method: 'transfer', src: 'sora');
    if (back == 1) add(on(10), 'in', 2500000, 'Bonus', note: 'bonus proyek', method: 'transfer', src: 'sora');
    if (back.isEven)
      add(
        on(18),
        'in',
        around(1200000, 0.3),
        'Usaha',
        merchant: 'Klien freelance',
        note: 'desain logo',
        method: 'transfer',
      );

    add(on(1), 'out', 2200000, 'Tempat Tinggal', merchant: 'Kos Melati', need: true, method: 'transfer');
    add(
      on(5),
      'out',
      around(350000, 0.15),
      'Tagihan & Utilitas',
      merchant: 'PLN',
      note: 'token listrik',
      need: true,
      method: 'ewallet',
      src: 'sora',
    );
    add(on(7), 'out', 330000, 'Tagihan & Utilitas', merchant: 'IndiHome', need: true, method: 'debit');
    add(
      on(9),
      'out',
      150000,
      'Tagihan & Utilitas',
      merchant: 'Telkomsel',
      note: 'paket data',
      need: true,
      method: 'ewallet',
    );
    add(on(10), 'out', 54000, 'Langganan', merchant: 'Netflix', need: false, method: 'kredit'); // l10n-ignore: stored category key
    add(on(12), 'out', 54990, 'Langganan', merchant: 'Spotify', need: false, method: 'kredit'); // l10n-ignore: stored category key
    add(on(15), 'out', 250000, 'Langganan', merchant: 'Gym Fit+', need: false, method: 'debit'); // l10n-ignore: stored category key
    add(
      on(20),
      'out',
      750000,
      'Cicilan & Utang', // l10n-ignore: stored category key
      merchant: 'Shopee PayLater',
      note: 'cicilan HP',
      need: true,
      method: 'ewallet',
    );
    add(
      on(26),
      'out',
      1000000,
      'Tabungan & Investasi',
      merchant: 'Bibit',
      note: 'reksadana',
      need: true,
      method: 'transfer',
    );
    add(on(27), 'out', 500000, 'Keluarga', note: 'kirim ke ibu', need: true, method: 'transfer', src: 'sora');

    for (var day = 1; day <= days; day++) {
      final d = on(day);
      final weekend = d.weekday >= DateTime.saturday;
      add(
        d,
        'out',
        around(weekend ? 45000 : 25000, 0.3),
        'Makan & Minum',
        merchant: pick(['Warteg Bahari', 'Bakso Pak Kumis', 'Nasi Padang Sederhana', 'Mie Gacoan']),
        need: true,
        method: 'tunai',
        src: rnd.nextBool() ? 'sora' : 'manual',
      );
      if (!weekend && rnd.nextDouble() < 0.8)
        add(
          d,
          'out',
          around(22000, 0.4),
          'Transportasi',
          merchant: pick(['Grab', 'Gojek']),
          need: true,
          method: 'ewallet',
          src: 'sora',
        );
      // the small daily leak: coffee, more of it lately
      if (rnd.nextDouble() < (back == 0 ? 0.75 : 0.45)) {
        add(
          d,
          'out',
          around(28000, 0.3),
          'Makan & Minum',
          merchant: pick(['Kopi Kenangan', 'Janji Jiwa', 'Starbucks']),
          need: false,
          method: 'ewallet',
          src: 'sora',
          tags: const ['ngopi'],
        );
      }
      if (weekend && rnd.nextDouble() < 0.5)
        add(
          d,
          'out',
          around(85000, 0.4),
          'Makan & Minum',
          merchant: pick(['GoFood', 'ShopeeFood']),
          need: false,
          method: 'ewallet',
        );
      if (weekend && rnd.nextDouble() < 0.25)
        add(
          d,
          'out',
          around(120000, 0.3),
          'Hiburan',
          merchant: pick(['XXI', 'CGV', 'Timezone']),
          need: false,
          method: 'debit',
        );
      if (d.weekday == DateTime.sunday) {
        add(
          d,
          'out',
          0,
          'Belanja Harian',
          merchant: 'Superindo',
          method: 'debit',
          src: 'struk',
          need: true,
          items: [
            TxnItem(name: 'Beras 5kg', price: around(72000, 0.05), cat: 'Belanja Harian'),
            TxnItem(name: 'Telur 1kg', price: around(29000, 0.1), cat: 'Belanja Harian'),
            TxnItem(name: 'Sabun & sampo', price: around(45000, 0.2), cat: 'Belanja Harian'),
            TxnItem(name: 'Coklat & snack', price: around(38000, 0.3), cat: 'Makan & Minum'),
          ],
        );
        final id = 'demo${n - 1}';
        final t = txns[id];
        if (t != null && t.amount == 0) txns[id] = t.copyWith(amount: t.items.fold<int>(0, (s, i) => s + i.price));
      }
      if (rnd.nextDouble() < 0.08)
        add(d, 'out', around(35000, 0.5), 'Belanja Harian', merchant: 'Indomaret', need: true, method: 'tunai');
      if (rnd.nextDouble() < 0.06)
        add(d, 'out', around(220000, 0.6), 'Kesehatan', merchant: 'Apotek K24', need: true, method: 'debit');
    }
    add(on(8), 'out', 45000, 'Sosial & Donasi', note: 'sedekah Jumat', need: true, method: 'tunai');
    add(
      on(14),
      'out',
      around(300000, 0.4),
      'Pendidikan',
      merchant: 'Udemy',
      note: 'kursus Flutter',
      need: true,
      method: 'kredit',
    );
  }
  // this month's splurge, so "berlebih" has something to say
  add(
    DateTime(today.year, today.month, min(today.day, 16)),
    'out',
    1850000,
    'Belanja',
    merchant: 'Tokopedia',
    note: 'sepatu lari',
    need: false,
    method: 'kredit',
    tags: const ['olahraga'],
  );
  add(
    DateTime(today.year, today.month, min(today.day, 21)),
    'out',
    650000,
    'Hiburan',
    merchant: 'Tiket.com',
    note: 'konser',
    need: false,
    method: 'kredit',
  );

  return FinData(
    txns: txns,
    budgets: const {
      'Makan & Minum': 2000000,
      'Transportasi': 600000,
      'Hiburan': 400000,
      'Belanja': 750000,
      'Langganan': 400000, // l10n-ignore: stored category key
    },
    rules: const {},
  );
}
