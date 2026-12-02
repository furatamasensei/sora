import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/l10n/app_localizations.dart';
import 'package:sora/l10n/errors.dart';

void main() {
  late AppLocalizations id;
  setUpAll(() async => id = await AppLocalizations.delegate.load(const Locale('id')));

  String of(int status, [Object? data]) => userError(id, ApiResponse(status, data));

  test('a known code reads in the user\'s language', () {
    expect(of(400, {'code': 'subscription_inactive', 'error': 'subscription is not active'}), id.serverErrorSubscriptionInactive);
    expect(of(429, {'code': 'quota_exceeded'}), id.serverErrorQuotaExceeded);
    // any code the server lists, not only the two that used to be special
    expect(of(409, {'code': 'integration_not_installed'}), id.serverErrorIntegrationNotInstalled);
    // the old field and values keep working
    expect(of(402, {'kode': 'langganan'}), id.serverErrorSubscriptionInactive);
    expect(of(402, {'kode': 'kuota'}), id.serverErrorQuotaExceeded);
  });

  test('no code: a generic line by the kind of failure, never the server text', () {
    expect(of(0), id.errorOffline);
    expect(of(503, {'error': 'internal error'}), id.errorServer);
    expect(of(401), id.errorNotAllowed);
    expect(of(403, {'error': 'forbidden'}), id.errorNotAllowed);
    expect(of(404, {'error': 'not found'}), id.errorNotFound);
    expect(of(422, {'error': 'bad request'}), id.errorRequest);
    expect(of(400, {'code': 'something_new', 'error': 'raw English'}), id.errorRequest);
    expect(of(400, {'error': 'raw English'}), isNot('raw English'));
  });
}
