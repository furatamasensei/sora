import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/integrations/bloc/integrations_cubit.dart';
import 'package:sora/features/integrations/data/integrations_repository.dart';

import 'fake_marketplace.dart';

class _ThrowingGoogle extends FakeGoogle {
  @override
  Future<String?> serverAuthCode(List<String> scopes, {bool signedIn = false}) async => throw StateError('network');
}

void main() {
  IntegrationsCubit cubit(FakeGoogle google) => IntegrationsCubit(
    IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: FakeServer(allTools())), google: google),
  );

  test('an install Google fails on clears busy and answers a generic error', () async {
    final c = cubit(_ThrowingGoogle());
    final r = await c.install('gmail');
    expect(c.state.busy, isNull);
    expect(r, isNotNull);
    expect(r!.ok, isFalse);
  });

  test('an install the owner cancels clears busy and stays quiet', () async {
    final c = cubit(FakeGoogle());
    expect(await c.install('gmail'), isNull);
    expect(c.state.busy, isNull);
  });

  test('the Calendar permission installs through the integrations route with the identity scopes', () async {
    final google = FakeGoogle('code');
    final server = FakeServer(allTools());
    final cal = CalendarRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: google);
    expect(await cal.connect(), isTrue);
    expect(google.asked.single, [calendarScope, ...identityScopes]);
    expect(server.calls, contains('POST /integrations/calendar/install'));
    expect(server.tools['calendar']!['installed'], isTrue);
  });
}
