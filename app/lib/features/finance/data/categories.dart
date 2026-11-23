// The fixed categories (the same as Sora's `keuangan` tool in core/src/finance.rs), their look, and the quick local
// guess from what the user typed: a merchant they corrected before, else well-known Indonesian names and words.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

const outCats = [
  'Makan & Minum', 'Belanja Harian', 'Transportasi', 'Tagihan & Utilitas', 'Tempat Tinggal', 'Kesehatan', 'Pendidikan',
  'Hiburan', 'Langganan', 'Belanja', 'Keluarga', 'Sosial & Donasi', 'Cicilan & Utang', 'Tabungan & Investasi', 'Lainnya',
];
const inCats = ['Gaji', 'Bonus', 'Usaha', 'Investasi', 'Transfer Masuk', 'Lainnya'];

const methods = {'tunai': 'Tunai', 'debit': 'Debit', 'kredit': 'Kartu kredit', 'ewallet': 'E-wallet', 'transfer': 'Transfer'};

const _look = <String, (IconData, Color)>{
  'Makan & Minum': (TablerIcons.toolsKitchen2, Color(0xFFE8833A)),
  'Belanja Harian': (TablerIcons.basket, Color(0xFF6BAA45)),
  'Transportasi': (TablerIcons.car, Color(0xFF3D8BD9)),
  'Tagihan & Utilitas': (TablerIcons.bulb, Color(0xFFE0B13A)),
  'Tempat Tinggal': (TablerIcons.home, Color(0xFF8C6BD1)),
  'Kesehatan': (TablerIcons.firstAidKit, Color(0xFFD9534F)),
  'Pendidikan': (TablerIcons.school, Color(0xFF2FA4A9)),
  'Hiburan': (TablerIcons.deviceTv, Color(0xFFD45DA8)),
  'Langganan': (TablerIcons.repeat, Color(0xFF7C8CF0)),
  'Belanja': (TablerIcons.shoppingBag, Color(0xFFC77D4E)),
  'Keluarga': (TablerIcons.users, Color(0xFF5B9E8F)),
  'Sosial & Donasi': (TablerIcons.heartHandshake, Color(0xFFE77A8C)),
  'Cicilan & Utang': (TablerIcons.creditCard, Color(0xFF9A6B5B)),
  'Tabungan & Investasi': (TablerIcons.pigMoney, Color(0xFF3BAA7A)),
  'Gaji': (TablerIcons.briefcase, Color(0xFF3BAA7A)),
  'Bonus': (TablerIcons.gift, Color(0xFF6BC08F)),
  'Usaha': (TablerIcons.buildingBank, Color(0xFF4F9D69)),
  'Investasi': (TablerIcons.trendingUp, Color(0xFF2E8B57)),
  'Transfer Masuk': (TablerIcons.arrowsExchange, Color(0xFF7FB77E)),
};

IconData catIcon(String cat) => _look[cat]?.$1 ?? TablerIcons.dots;
Color catColor(String cat) => _look[cat]?.$2 ?? const Color(0xFF9AA0A6);

/// `m_<slug>`: a merchant's learned rule id (as `rule_id` in core).
String ruleId(String merchant) {
  final s = merchant.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return 'm_${s.length > 60 ? s.substring(0, 60) : s}';
}

/// A category guessed without the network, with whether it is a need.
typedef Guess = ({String cat, bool? need});

/// Words (lower case, matched as whole words) → category, need.
const _keywords = <(List<String>, String, bool?)>[
  (['gofood', 'grabfood', 'shopeefood', 'kopi', 'coffee', 'starbucks', 'janji jiwa', 'kfc', 'mcd', 'mcdonald', 'bakso', 'mie', 'nasi', 'sate', 'warteg', 'makan', 'minum', 'resto', 'cafe', 'kafe', 'boba', 'martabak', 'jajan', 'snack', 'roti'], 'Makan & Minum', null),
  (['indomaret', 'alfamart', 'alfamidi', 'superindo', 'hypermart', 'transmart', 'giant', 'lotte mart', 'sayur', 'beras', 'telur', 'pasar', 'galon', 'sabun', 'deterjen', 'minyak goreng'], 'Belanja Harian', true),
  (['grab', 'gojek', 'gocar', 'goride', 'maxim', 'bensin', 'pertalite', 'pertamax', 'spbu', 'pertamina', 'shell', 'parkir', 'tol', 'krl', 'mrt', 'transjakarta', 'kereta', 'kai', 'tiket pesawat', 'ojek', 'busway', 'servis motor', 'servis mobil'], 'Transportasi', true),
  (['pln', 'listrik', 'token', 'pdam', 'air', 'indihome', 'wifi', 'internet', 'pulsa', 'paket data', 'telkomsel', 'xl', 'indosat', 'gas', 'bpjs', 'pajak'], 'Tagihan & Utilitas', true),
  (['kos', 'kost', 'sewa', 'kontrakan', 'ipl', 'apartemen'], 'Tempat Tinggal', true),
  (['apotek', 'obat', 'dokter', 'klinik', 'rumah sakit', 'halodoc', 'vitamin', 'kimia farma', 'guardian'], 'Kesehatan', true),
  (['spp', 'kursus', 'buku', 'udemy', 'sekolah', 'kuliah', 'les'], 'Pendidikan', true),
  (['bioskop', 'xxi', 'cgv', 'game', 'steam', 'konser', 'karaoke', 'liburan', 'hotel', 'wisata', 'tiket'], 'Hiburan', false),
  (['netflix', 'spotify', 'youtube premium', 'disney', 'vidio', 'icloud', 'google one', 'chatgpt', 'langganan', 'membership', 'gym'], 'Langganan', false),
  (['shopee', 'tokopedia', 'lazada', 'tiktok shop', 'blibli', 'zalora', 'uniqlo', 'baju', 'sepatu', 'gadget'], 'Belanja', false),
  (['orang tua', 'ortu', 'anak', 'istri', 'suami', 'keluarga', 'popok', 'susu formula'], 'Keluarga', true),
  (['zakat', 'infaq', 'sedekah', 'donasi', 'kondangan', 'kado', 'sumbangan', 'arisan'], 'Sosial & Donasi', null),
  (['cicilan', 'kredit', 'paylater', 'pinjol', 'utang', 'hutang', 'kpr', 'leasing'], 'Cicilan & Utang', true),
  (['tabungan', 'nabung', 'reksadana', 'saham', 'emas', 'deposito', 'bibit', 'ajaib', 'crypto'], 'Tabungan & Investasi', true),
];

const _inKeywords = <(List<String>, String)>[
  (['gaji', 'gajian', 'salary', 'upah'], 'Gaji'),
  (['bonus', 'thr', 'insentif', 'komisi'], 'Bonus'),
  (['jualan', 'usaha', 'omzet', 'penjualan', 'proyek', 'freelance', 'klien'], 'Usaha'),
  (['dividen', 'bunga', 'imbal hasil', 'profit saham'], 'Investasi'),
  (['transfer', 'kiriman', 'dikasih', 'hadiah'], 'Transfer Masuk'),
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
    if (name.length >= 3 && _has(t.replaceAll(RegExp(r'[^a-z0-9]+'), ' '), name) && cats.contains(e.value)) return (cat: e.value, need: null);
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
