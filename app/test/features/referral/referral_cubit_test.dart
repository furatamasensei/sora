import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/load_status.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/referral/bloc/referral_cubit.dart';
import 'package:sora/features/referral/data/referral_repository.dart';

import '../../support/fake_server.dart';

class MockReferralRepo extends ReferralRepository {
  MockReferralRepo(this.result, {this.answer, this.error = false}) : super(apiOn(ScriptedServer((m, p, b) => (200, {}))));
  ReferralInfo? result;
  ReferralInfo? answer;
  bool error;

  @override
  ReferralInfo? get snapshot => result;

  @override
  Future<ReferralInfo?> fetch() async => result;

  @override
  Future<ReferralInfo> redeem(String code) async {
    if (error) throw const ReferralError(ApiResponse(409, {'code': 'already_referred'}));
    result = answer;
    return answer!;
  }
}

void main() {
  const fresh = ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: true, daysLeft: 7);

  test('the page opens from the last read with no spinner', () {
    final cubit = ReferralCubit(MockReferralRepo(fresh));
    expect((cubit.state.info, cubit.state.status), (fresh, LoadStatus.ready));
  });

  test('an entered code replaces the page and is saved once', () async {
    const after = ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: false, daysLeft: 0, friendCode: 'XYZ789');
    final cubit = ReferralCubit(MockReferralRepo(fresh, answer: after));
    await cubit.redeem('xyz789');
    expect((cubit.state.info!.friendCode, cubit.state.saved, cubit.state.busy), ('XYZ789', true, false));
    expect(cubit.state.refusal, isNull);
  });

  test('a refused code leaves the field and says why', () async {
    final cubit = ReferralCubit(MockReferralRepo(fresh, error: true));
    await cubit.redeem('ABC234');
    expect((cubit.state.busy, cubit.state.saved, cubit.state.refusal?.status), (false, false, 409));
    expect(cubit.state.info, fresh);
  });
}
