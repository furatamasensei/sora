// Sorting a record into a category, and reading a receipt photo, with the model Sora uses (through the server's
// proxy). The quick local guess (categories.dart) comes first; learned merchant rules always win over the model.
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/model_choice.dart';
import '../../../core/network/api_client.dart';
import 'categories.dart';
import 'txn.dart';

// l10n-ignore: instructions to the model; the categories in them are the stored keys, and none of this is shown.
const _rules =
    '\nKategori pengeluaran: Makan & Minum, Belanja Harian, Transportasi, Tagihan & Utilitas, Tempat Tinggal, Kesehatan, Pendidikan, Hiburan, Langganan, Belanja, Keluarga, Sosial & Donasi, Cicilan & Utang, Tabungan & Investasi, Lainnya.\n' // l10n-ignore: instructions to the model, not shown
    'Kategori pemasukan: Gaji, Bonus, Usaha, Investasi, Transfer Masuk, Lainnya.\n' // l10n-ignore: instructions to the model, not shown
    'Panduan: makanan siap saji, kopi, jajan, ojek makanan (GoFood/GrabFood) = Makan & Minum; kebutuhan dapur, toiletries, minimarket/supermarket (Indomaret, Alfamart) = Belanja Harian; ojek/taksi online, bensin, parkir, tol, KRL = Transportasi; listrik/PLN, air, internet, pulsa, BPJS, pajak = Tagihan & Utilitas; kos/sewa = Tempat Tinggal; Netflix/Spotify/gym/aplikasi bulanan = Langganan; marketplace, pakaian, gadget = Belanja; paylater/cicilan/pinjaman = Cicilan & Utang.\n' // l10n-ignore: instructions to the model, not shown
    'need: true bila kebutuhan pokok (makan sehari-hari, tagihan, transport kerja, kesehatan), false bila keinginan (jajan, nongkrong, hiburan, barang non-pokok).'; // l10n-ignore: instructions to the model, not shown

class Classifier {
  Classifier(this._api);
  final ApiClient _api;

  Future<String?> _ask(List<Object> content, {int maxTokens = 400}) async {
    final r = await _api.send(
      'POST',
      '/v1/openrouter/chat/completions',
      body: {
        'model': modelChoice.value,
        'max_tokens': maxTokens,
        'temperature': 0,
        'messages': [
          {'role': 'user', 'content': content},
        ],
      },
    );
    if (!r.ok || r.data is! Map) return null;
    final c = (((r.data as Map)['choices'] as List?)?.firstOrNull as Map?)?['message']?['content'];
    return c is String ? c : null;
  }

  /// `t` with the category and need the model picks for it (unchanged when offline or refused).
  Future<Txn> classify(Txn t, {Map<String, String> rules = const {}}) async {
    final learned = rules[ruleId(t.merchant ?? '')];
    if (learned != null && (t.income ? inCats : outCats).contains(learned)) return t.copyWith(cat: learned);
    final reply = await _ask([
      {
        'type': 'text',
        'text':
            '$_rules\nTransaksi ${t.income ? 'pemasukan' : 'pengeluaran'} Rp${t.amount}: "${t.label}".\n'
            'Balas HANYA JSON: {"cat": "<kategori>", "need": true|false}',
      },
    ], maxTokens: 60);
    final picked = reply == null ? null : parseCategory(reply, income: t.income);
    if (picked == null) return t;
    return t.copyWith(cat: picked.cat, need: () => t.income ? null : picked.need ?? t.need);
  }

  /// A receipt photo as one spending record (dated today when the receipt shows no date); null when it can't be
  /// read or the network is down.
  Future<Txn?> readReceipt(
    Uint8List bytes,
    String mime, {
    required String today,
    Map<String, String> rules = const {},
  }) async {
    final reply = await _ask([
      {
        'type': 'text',
        'text':
            'Baca struk belanja ini. $_rules\nBalas HANYA JSON: {"merchant": "<nama toko>", "date": "YYYY-MM-DD"|null, ' // l10n-ignore: prompt sent to the model
            '"total": <rupiah utuh yang dibayar>, "method": "tunai"|"debit"|"kredit"|"ewallet"|"transfer"|null, ' // l10n-ignore: prompt sent to the model
            '"items": [{"name": "<nama>", "qty": <n>, "price": <total baris rupiah>, "cat": "<kategori>", "need": true|false}]}',
      },
      {
        'type': 'image_url',
        'image_url': {'url': 'data:$mime;base64,${base64Encode(bytes)}'},
      },
    ], maxTokens: 1500);
    return reply == null ? null : parseReceipt(reply, today: today, rules: rules);
  }

  /// The first `{…}` in a model's reply (it may wrap it in a code fence or a sentence).
  static Map<String, Object?>? _json(String reply) {
    final a = reply.indexOf('{');
    final b = reply.lastIndexOf('}');
    if (a < 0 || b <= a) return null;
    try {
      final v = jsonDecode(reply.substring(a, b + 1));
      return v is Map<String, Object?> ? v : null;
    } catch (_) {
      return null;
    }
  }

  static Guess? parseCategory(String reply, {required bool income}) {
    final m = _json(reply);
    final cat = m?['cat'];
    if (cat is! String) return null;
    final need = m!['need'];
    return (cat: (income ? inCats : outCats).contains(cat) ? cat : 'Lainnya', need: need is bool ? need : null);
  }

  /// A number the model wrote as a number or as text ("45000", "45.000").
  static num? _num(Object? v) => v is num
      ? v
      : v is String
      ? num.tryParse(v.replaceAll('.', '').replaceAll(',', '.').trim())
      : null;

  static Txn? parseReceipt(String reply, {required String today, Map<String, String> rules = const {}}) {
    try {
      return _receipt(reply, today: today, rules: rules);
    } catch (_) {
      return null; // a reply in an unexpected shape is an unreadable receipt, never a crash
    }
  }

  static Txn? _receipt(String reply, {required String today, required Map<String, String> rules}) {
    final m = _json(reply);
    if (m == null) return null;
    final items = [
      for (final i in (m['items'] as List?) ?? const [])
        // discount lines (negative) are left out: the total already has them, and categories scale to it
        if (i is Map && (_num(i['price']) ?? 0) >= 0)
          TxnItem(
            name: '${i['name'] ?? ''}',
            qty: _num(i['qty']) ?? 1,
            price: _num(i['price'])?.round() ?? 0,
            cat: outCats.contains(i['cat']) ? i['cat'] as String : 'Lainnya',
          ),
    ];
    final total = _num(m['total'])?.round() ?? items.fold<int>(0, (s, i) => s + i.price);
    if (total <= 0) return null;
    final merchant = m['merchant'] is String ? (m['merchant'] as String).trim() : null;
    // the category holding most of the money; a merchant the user corrected before keeps its category
    final byCat = <String, int>{};
    for (final i in items) {
      byCat[i.cat!] = (byCat[i.cat!] ?? 0) + i.price;
    }
    final rule = rules[ruleId(merchant ?? '')];
    final learned = outCats.contains(rule) ? rule : null;
    final top = byCat.entries.fold<MapEntry<String, int>?>(null, (b, e) => b == null || e.value > b.value ? e : b)?.key;
    final cat = learned ?? top ?? guessCategory(merchant ?? '', income: false)?.cat ?? 'Lainnya';
    // needs when most of the money went to needs
    final needs = [
      for (final i in (m['items'] as List?) ?? const [])
        if (i is Map && i['need'] == true) _num(i['price']) ?? 0,
    ];
    final needShare = total == 0 ? 0 : needs.fold<num>(0, (s, p) => s + p) / total;
    final date = m['date'] is String && DateTime.tryParse(m['date'] as String) != null ? m['date'] as String : today;
    return Txn(
      type: 'out',
      amount: total,
      cat: cat,
      at: date,
      merchant: merchant,
      need: items.isEmpty ? null : needShare >= 0.5,
      method: methods.containsKey(m['method']) ? m['method'] as String : null,
      src: 'struk',
      items: items,
    );
  }
}
