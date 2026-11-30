import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/finance/data/categories.dart';
import 'package:sora/features/finance/data/classifier.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';

import '../../support/fake_server.dart';

void main() {
  test('a record reads and writes the server shape; budgets and rules are told apart', () {
    final raw = {
      't1': {
        'type': 'out',
        'amount': 25000,
        'cat': 'Makan & Minum',
        'at': '2026-11-24',
        'need': true,
        'merchant': 'Bakso',
        'src': 'sora',
        'updated': 3,
      },
      'budget_hiburan': {'budget': true, 'cat': 'Hiburan', 'amount': 300000},
      'm_grab': {'rule': true, 'merchant': 'Grab', 'cat': 'Transportasi'},
    };
    final d = FinData.fromJson(raw);
    expect(d.txns['t1']!.toJson(), raw['t1']);
    expect(d.budgets, {'Hiburan': 300000});
    expect(d.rules, {'m_grab': 'Transportasi'});
    expect(budgetId('Makan & Minum'), 'budget_makan-minum');
    expect(ruleId(' Shopee Pay Later '), 'm_shopee-pay-later');
    final income = const Txn(type: 'in', amount: 1, cat: 'Gaji', at: '2026-11-01', need: true);
    expect(income.toJson().containsKey('need'), false, reason: 'need is for spending only');
  });

  test('local guess: learned merchants first, then known names and words', () {
    expect(guessCategory('Grab', income: false)?.cat, 'Transportasi');
    expect(guessCategory('Indomaret Pakis', income: false)?.cat, 'Belanja Harian');
    expect(guessCategory('netflix', income: false)?.cat, 'Langganan');
    expect(guessCategory('GoFood · ayam geprek', income: false)?.cat, 'Makan & Minum');
    expect(guessCategory('gajian november', income: true)?.cat, 'Gaji');
    expect(guessCategory('Grab', income: false, rules: {'m_grab': 'Makan & Minum'})?.cat, 'Makan & Minum');
    expect(guessCategory('toko pak budi', income: false, rules: {'m_pak-budi': 'Keluarga'})?.cat, 'Keluarga');
    expect(guessCategory('xyzzy', income: false), isNull);
    expect(
      guessCategory('airpods', income: false)?.cat,
      isNot('Tagihan & Utilitas'),
      reason: 'whole words only: "air" is not "airpods"',
    );
  });

  test('a model reply becomes a category; anything outside the list is Lainnya', () {
    expect(Classifier.parseCategory('```json\n{"cat": "Transportasi", "need": true}\n```', income: false), (
      cat: 'Transportasi',
      need: true,
    ));
    expect(Classifier.parseCategory('{"cat": "Jajan"}', income: false)?.cat, 'Lainnya');
    expect(
      Classifier.parseCategory('{"cat": "Hiburan"}', income: true)?.cat,
      'Lainnya',
      reason: 'income has its own list',
    );
    expect(Classifier.parseCategory('maaf', income: false), isNull);
  });

  test('a receipt reply becomes one record split by item category', () {
    const reply =
        'Berikut: {"merchant": "Superindo", "date": "2026-11-20", "total": 87500, "method": "debit", "items": ['
        '{"name": "Beras 5kg", "qty": 1, "price": 70000, "cat": "Belanja Harian", "need": true},'
        '{"name": "Coklat", "qty": 2, "price": 20000, "cat": "Makan & Minum", "need": false}]}';
    final t = Classifier.parseReceipt(reply, today: '2026-11-24')!;
    expect(
      (t.amount, t.cat, t.at, t.method, t.src, t.need),
      (87500, 'Belanja Harian', '2026-11-20', 'debit', 'struk', true),
    );
    expect(t.items.map((i) => i.cat), ['Belanja Harian', 'Makan & Minum']);
    final learned = Classifier.parseReceipt(reply, today: '2026-11-24', rules: {'m_superindo': 'Keluarga'})!;
    expect(learned.cat, 'Keluarga');
    final noDate = Classifier.parseReceipt(
      '{"merchant": "X", "date": null, "total": 5000, "items": []}',
      today: '2026-11-24',
    )!;
    expect((noDate.at, noDate.cat), ('2026-11-24', 'Lainnya'));
    expect(Classifier.parseReceipt('{"total": 0}', today: '2026-11-24'), isNull, reason: 'unreadable');
  });

  test('classify asks the model, but a learned merchant never does', () async {
    var asked = 0;
    final api = apiOn(
      ScriptedServer((m, p, b) {
        asked++;
        return (
          200,
          {
            'choices': [
              {
                'message': {'content': '{"cat": "Hiburan", "need": false}'},
              },
            ],
          },
        );
      }),
    );
    final c = Classifier(api);
    const t = Txn(type: 'out', amount: 50000, cat: 'Lainnya', at: '2026-11-24', merchant: 'Timezone');
    final r = await c.classify(t);
    expect((r.cat, r.need, asked), ('Hiburan', false, 1));
    final l = await c.classify(t, rules: {'m_timezone': 'Keluarga'});
    expect((l.cat, asked), ('Keluarga', 1));
  });

  test('the repository saves per id and keeps what it saved in memory', () async {
    final server = <String, Object?>{};
    final repo = FinanceRepository(
      apiOn(
        ScriptedServer((m, p, b) {
          if (m == 'PUT') (b! as Map).forEach((k, v) => v == null ? server.remove(k) : server['$k'] = v);
          return (200, server);
        }),
      ),
    );
    await repo.prefetch();
    expect(repo.snapshot!.txns, isEmpty);
    await repo.saveAll({'t1': const Txn(type: 'out', amount: 1, cat: 'Lainnya', at: '2026-11-24').toJson()});
    expect(repo.snapshot!.txns.keys, ['t1']);
    await repo.saveAll({'t1': null});
    expect(repo.snapshot!.txns, isEmpty);
  });
}
