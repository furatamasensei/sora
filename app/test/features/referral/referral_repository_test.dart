import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/referral/data/referral_repository.dart';

import '../../support/fake_server.dart';

void main() {
  test('the referral page reads the code, the counts and the window', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'kode': 'ABC234',
      'teman': 2,
      'aktif': 1,
      'bonus': 1,
      'bisa_isi': false,
      'sisa_hari': 0,
      'kode_teman': 'XYZ789',
    })));
    final info = await ReferralRepository(api).fetch();
    expect((info!.code, info.joined, info.paid), ('ABC234', 2, 1));
    expect((info.bonus, info.bonusPercent), (1, 50));
    expect((info.canEnter, info.daysLeft), (false, 0));
    expect((info.entered, info.friendCode), (true, 'XYZ789'));
  });

  test('a fresh account may still enter a code', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'kode': 'ABC234',
      'teman': 0,
      'aktif': 0,
      'bonus': 0,
      'bisa_isi': true,
      'sisa_hari': 7,
      'kode_teman': null,
    })));
    final info = await ReferralRepository(api).fetch();
    expect((info!.canEnter, info.daysLeft, info.entered), (true, 7, false));
  });

  test('no reply at all: unknown, not an error', () async {
    final api = apiOn(ScriptedServer((m, p, b) => throw 'offline'));
    expect(await ReferralRepository(api).fetch(), isNull);
  });

  test('a code is posted as typed and the answer replaces the page', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'kode': 'ABC234', 'teman': 0, 'aktif': 0, 'bonus': 0, 'bisa_isi': false, 'sisa_hari': 0, 'kode_teman': 'MINE23'});
    }));
    final repo = ReferralRepository(api);
    final info = await repo.redeem('MINE23');
    expect(seen, ['POST /referral/redeem {kode: MINE23}']);
    expect(info.friendCode, 'MINE23');
    expect(repo.snapshot, same(info), reason: 'the page keeps what the server answered');
  });

  test('the server refusal reaches the page as an error', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (409, {'code': 'already_referred'})));
    expect(
      () => ReferralRepository(api).redeem('ABC234'),
      throwsA(isA<ReferralError>()),
    );
  });
}
