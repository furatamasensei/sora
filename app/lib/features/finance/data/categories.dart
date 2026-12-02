// The fixed categories (the same as Sora's `keuangan` tool in core/src/finance.rs), their look, and the quick local
// guess from what the user typed: a merchant they corrected before, else well-known Indonesian names and words.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';

const outCats = [
  'Makan & Minum',
  'Belanja Harian',
  'Transportasi',
  'Tagihan & Utilitas',
  'Tempat Tinggal',
  'Kesehatan',
  'Pendidikan',
  'Hiburan',
  'Langganan', // l10n-ignore: stored category key, shown through catLabelFor
  'Belanja',
  'Keluarga',
  'Sosial & Donasi',
  'Cicilan & Utang', // l10n-ignore: stored category key, shown through catLabelFor
  'Tabungan & Investasi',
  'Lainnya',
];
const inCats = ['Gaji', 'Bonus', 'Usaha', 'Investasi', 'Transfer Masuk', 'Lainnya']; // l10n-ignore: stored category key, shown through catLabelFor

/// The mirror records of debts (as `LOAN_CAT` in core/src/finance.rs): loans, never spending or income.
const loanCat = 'Pinjaman';

const methods = {
  'tunai': 'Tunai',
  'debit': 'Debit',
  'kredit': 'Kartu kredit',
  'ewallet': 'E-wallet',
  'transfer': 'Transfer',
};

// hues from the validated chart palette; categories sharing a hue are always shown with their icon and name
const _look = <String, (IconData, Color)>{
  'Makan & Minum': (TablerIcons.toolsKitchen2, Color(0xFFEB6834)),
  'Belanja Harian': (TablerIcons.basket, Color(0xFF1BAF7A)),
  'Transportasi': (TablerIcons.car, Color(0xFF2A78D6)),
  'Tagihan & Utilitas': (TablerIcons.bulb, Color(0xFFEDA100)),
  'Tempat Tinggal': (TablerIcons.home, Color(0xFF6250D6)),
  'Kesehatan': (TablerIcons.firstAidKit, Color(0xFFE34948)),
  'Pendidikan': (TablerIcons.school, Color(0xFF2A78D6)),
  'Hiburan': (TablerIcons.deviceTv, Color(0xFFE87BA4)),
  'Langganan': (TablerIcons.repeat, Color(0xFF6250D6)), // l10n-ignore: stored category key, shown through catLabelFor
  'Belanja': (TablerIcons.shoppingBag, Color(0xFFE87BA4)),
  'Keluarga': (TablerIcons.users, Color(0xFF1BAF7A)),
  'Sosial & Donasi': (TablerIcons.heartHandshake, Color(0xFFEDA100)),
  'Cicilan & Utang': (TablerIcons.creditCard, Color(0xFFE34948)), // l10n-ignore: stored category key, shown through catLabelFor
  'Tabungan & Investasi': (TablerIcons.pigMoney, Color(0xFF008300)),
  'Gaji': (TablerIcons.briefcase, Color(0xFF008300)),
  'Bonus': (TablerIcons.gift, Color(0xFF1BAF7A)),
  'Usaha': (TablerIcons.buildingBank, Color(0xFF2A78D6)),
  'Investasi': (TablerIcons.trendingUp, Color(0xFF6250D6)),
  'Transfer Masuk': (TablerIcons.arrowsExchange, Color(0xFFEDA100)), // l10n-ignore: stored category key, shown through catLabelFor
  'Pinjaman': (TablerIcons.cashBanknoteMoveBack, Color(0xFF6E7781)),
};

IconData catIcon(String cat) => _look[cat]?.$1 ?? TablerIcons.dots;
Color catColor(String cat) => _look[cat]?.$2 ?? const Color(0xFF9AA0A6);

/// A category as the user sees it. The stored value stays Indonesian (it is the key the server and Sora use);
/// an unknown one shows as stored.
String catLabel(BuildContext context, String cat) => catLabelFor(context.l10n, cat);

/// [catLabel], for a caller that has the texts but no context (the data layer's insights).
String catLabelFor(AppLocalizations l10n, String cat) => switch (cat) {
  'Makan & Minum' => l10n.financeCatFoodDrink,
  'Belanja Harian' => l10n.financeCatGroceries,
  'Transportasi' => l10n.financeCatTransport,
  'Tagihan & Utilitas' => l10n.financeCatBills,
  'Tempat Tinggal' => l10n.financeCatHousing,
  'Kesehatan' => l10n.financeCatHealth,
  'Pendidikan' => l10n.financeCatEducation,
  'Hiburan' => l10n.financeCatFun,
  'Langganan' => l10n.financeCatSubscriptions, // l10n-ignore: stored category key, shown through catLabelFor
  'Belanja' => l10n.financeCatShopping,
  'Keluarga' => l10n.financeCatFamily,
  'Sosial & Donasi' => l10n.financeCatGiving,
  'Cicilan & Utang' => l10n.financeCatInstalments, // l10n-ignore: stored category key, shown through catLabelFor
  'Tabungan & Investasi' => l10n.financeCatSavings,
  'Lainnya' => l10n.financeCatOther,
  'Pinjaman' => l10n.financeCatLoanMirror,
  'Gaji' => l10n.financeCatSalary,
  'Bonus' => l10n.financeCatBonus,
  'Usaha' => l10n.financeCatBusiness,
  'Investasi' => l10n.financeCatInvestment,
  'Transfer Masuk' => l10n.financeCatIncomingTransfer, // l10n-ignore: stored category key, shown through catLabelFor
  _ => cat,
};

/// How a payment method shows; the stored value stays Indonesian.
String methodLabel(BuildContext context, String method) => methodLabelFor(context.l10n, method);

/// [methodLabel] for a caller with the texts but no context.
String methodLabelFor(AppLocalizations l10n, String method) => switch (method) {
  'tunai' => l10n.financeMethodCash,
  'debit' => l10n.financeMethodDebit,
  'kredit' => l10n.financeMethodCredit,
  'ewallet' => l10n.financeMethodEwallet,
  'transfer' => l10n.financeMethodTransfer,
  _ => method,
};

/// Income and spending in charts (aqua and orange: apart for colour-blind readers too), per theme brightness.
Color incomeColor(Brightness b) => b == Brightness.dark ? const Color(0xFF199E70) : const Color(0xFF1BAF7A);
Color spendColor(Brightness b) => b == Brightness.dark ? const Color(0xFFD95926) : const Color(0xFFEB6834);

/// `m_<slug>`: a merchant's learned rule id (as `rule_id` in core).
String ruleId(String merchant) {
  final s = merchant.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return 'm_${s.length > 60 ? s.substring(0, 60) : s}';
}

/// A category guessed without the network, with whether it is a need.
typedef Guess = ({String cat, bool? need});

/// Words (lower case, matched as whole words) → category, need.
const _keywords = <(List<String>, String, bool?)>[
  (
    [
      'gofood',
      'grabfood',
      'shopeefood',
      'kopi',
      'coffee',
      'starbucks',
      'janji jiwa',
      'kfc',
      'mcd',
      'mcdonald',
      'bakso',
      'mie',
      'nasi',
      'sate',
      'warteg',
      'makan',
      'minum',
      'resto',
      'cafe',
      'kafe',
      'boba',
      'martabak',
      'jajan',
      'snack',
      'roti',
    ],
    'Makan & Minum',
    null,
  ),
  (
    [
      'indomaret',
      'alfamart',
      'alfamidi',
      'superindo',
      'hypermart',
      'transmart',
      'giant',
      'lotte mart',
      'sayur',
      'beras',
      'telur',
      'pasar',
      'galon',
      'sabun',
      'deterjen',
      'minyak goreng',
    ],
    'Belanja Harian',
    true,
  ),
  (
    [
      'grab',
      'gojek',
      'gocar',
      'goride',
      'maxim',
      'bensin',
      'pertalite',
      'pertamax',
      'spbu',
      'pertamina',
      'shell',
      'parkir',
      'tol',
      'krl',
      'mrt',
      'transjakarta',
      'kereta',
      'kai',
      'tiket pesawat',
      'ojek',
      'busway',
      'servis motor',
      'servis mobil',
    ],
    'Transportasi',
    true,
  ),
  (
    [
      'pln',
      'listrik',
      'token',
      'pdam',
      'air',
      'indihome',
      'wifi',
      'internet',
      'pulsa',
      'paket data',
      'telkomsel',
      'xl',
      'indosat',
      'gas',
      'bpjs',
      'pajak',
    ],
    'Tagihan & Utilitas',
    true,
  ),
  (['kos', 'kost', 'sewa', 'kontrakan', 'ipl', 'apartemen'], 'Tempat Tinggal', true),
  (
    ['apotek', 'obat', 'dokter', 'klinik', 'rumah sakit', 'halodoc', 'vitamin', 'kimia farma', 'guardian'],
    'Kesehatan',
    true,
  ),
  (['spp', 'kursus', 'buku', 'udemy', 'sekolah', 'kuliah', 'les'], 'Pendidikan', true),
  (
    ['bioskop', 'xxi', 'cgv', 'game', 'steam', 'konser', 'karaoke', 'liburan', 'hotel', 'wisata', 'tiket'],
    'Hiburan',
    false,
  ),
  (
    [
      'netflix',
      'spotify',
      'youtube premium',
      'disney',
      'vidio',
      'icloud',
      'google one',
      'chatgpt',
      'langganan',
      'membership',
      'gym',
    ],
    'Langganan', // l10n-ignore: stored category key, shown through catLabelFor
    false,
  ),
  (
    ['shopee', 'tokopedia', 'lazada', 'tiktok shop', 'blibli', 'zalora', 'uniqlo', 'baju', 'sepatu', 'gadget'],
    'Belanja',
    false,
  ),
  (['orang tua', 'ortu', 'anak', 'istri', 'suami', 'keluarga', 'popok', 'susu formula'], 'Keluarga', true),
  (['zakat', 'infaq', 'sedekah', 'donasi', 'kondangan', 'kado', 'sumbangan', 'arisan'], 'Sosial & Donasi', null),
  (['cicilan', 'kredit', 'paylater', 'pinjol', 'utang', 'hutang', 'kpr', 'leasing'], 'Cicilan & Utang', true), // l10n-ignore: stored category key, shown through catLabelFor
  (
    ['tabungan', 'nabung', 'reksadana', 'saham', 'emas', 'deposito', 'bibit', 'ajaib', 'crypto'],
    'Tabungan & Investasi',
    true,
  ),
];

const _inKeywords = <(List<String>, String)>[
  (['gaji', 'gajian', 'salary', 'upah'], 'Gaji'),
  (['bonus', 'thr', 'insentif', 'komisi'], 'Bonus'),
  (['jualan', 'usaha', 'omzet', 'penjualan', 'proyek', 'freelance', 'klien'], 'Usaha'),
  (['dividen', 'bunga', 'imbal hasil', 'profit saham'], 'Investasi'),
  (['transfer', 'kiriman', 'dikasih', 'hadiah'], 'Transfer Masuk'), // l10n-ignore: stored category key, shown through catLabelFor
];

bool _has(String text, String word) => RegExp(r"(^|[^a-z0-9])" + RegExp.escape(word) + r"($|[^a-z0-9])").hasMatch(text);

/// The category `text` (a merchant and/or note) most likely is: a learned merchant rule (`rules`: rule id → category)
/// first, then the word lists; null when nothing fits (the model decides).
Guess? guessCategory(String text, {required bool income, Map<String, String> rules = const {}}) {
  final t = text.toLowerCase().trim();
  if (t.isEmpty) return null;
  final cats = income ? inCats : outCats;
  final learned = rules[ruleId(t)];
  if (learned != null && cats.contains(learned)) return (cat: learned, need: null);
  for (final e in rules.entries) {
    final name = e.key.substring(2).replaceAll('-', ' ');
    if (name.length >= 3 && _has(t.replaceAll(RegExp(r'[^a-z0-9]+'), ' '), name) && cats.contains(e.value))
      return (cat: e.value, need: null);
  }
  if (income) {
    for (final (words, cat) in _inKeywords) {
      if (words.any((w) => _has(t, w))) return (cat: cat, need: null);
    }
    return null;
  }
  for (final (words, cat, need) in _keywords) {
    if (words.any((w) => _has(t, w))) return (cat: cat, need: need);
  }
  return null;
}
