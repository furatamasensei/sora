import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/integrations/data/integrations_repository.dart';

import 'fake_marketplace.dart';

void main() {
  test('load parses all five tools and their state', () async {
    final server = FakeServer(allTools(installed: {'calendar': true}, reconnect: {'calendar': 'reconnect'}, account: 'sora@gmail.com'));
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: FakeGoogle());
    final tools = (await repo.load())!;
    expect(tools.map((t) => t.id), ['calendar', 'sheets', 'docs', 'drive', 'gmail']);
    expect(tools.first.installed, isTrue);
    expect(tools.first.needsReconnect, isTrue);
    expect(tools.first.account, 'sora@gmail.com');
    expect(tools[1].installed, isFalse);
    expect(tools[1].needsReconnect, isFalse, reason: 'a tool that is not installed cannot need reconnecting');
  });

  test('prefetch keeps the tools in memory, so the page opens without loading', () async {
    final server = FakeServer(allTools(installed: {'calendar': true}));
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: FakeGoogle());
    expect(repo.snapshot, isNull);
    await repo.prefetch();
    expect(repo.snapshot!.first.installed, isTrue);
    repo.forget();
    expect(repo.snapshot, isNull, reason: 'signed out: nothing of the account stays');
  });

  test('load is null when the server cannot be reached', () async {
    final server = FakeServer(allTools())..fail = true;
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: FakeGoogle());
    expect(await repo.load(), isNull);
  });

  test('install asks Google for that tool\'s scope plus openid and email', () async {
    final google = FakeGoogle('server-auth-code');
    final server = FakeServer(allTools());
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: google);

    for (final (id, scopes) in [
      ('calendar', [calendarScope]),
      // the owner's existing spreadsheets need spreadsheets; drive.file files the ones Sora creates (specs/012 FR-011)
      ('sheets', [spreadsheetsScope, driveFileScope]),
      ('docs', [driveFileScope]),
      // no restricted scope: Drive sees only what Sora made or the owner picked (specs/028 FR-011)
      ('drive', [driveFileScope]),
      ('gmail', [gmailSendScope]),
    ]) {
      google.asked.clear();
      server.calls.clear();
      final r = (await repo.install(id))!;
      expect(r.ok, isTrue, reason: id);
      expect(google.asked.single, [...scopes, 'openid', 'email'], reason: '$id asks for its permission and the account identity');
      expect(server.calls.single, 'POST /integrations/$id/install');
    }
  });

  test('installing another tool asks again for the ones installed, so the new token keeps their access', () async {
    final google = FakeGoogle('server-auth-code');
    final server = FakeServer(allTools(installed: {'calendar': true, 'docs': true}));
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: google);
    await repo.load();
    await repo.install('gmail');
    expect(google.asked.single, [gmailSendScope, calendarScope, driveFileScope, 'openid', 'email']);
  });

  test('closing Google\'s screen installs nothing and is not an error', () async {
    final server = FakeServer(allTools());
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: FakeGoogle(null));
    expect(await repo.install('gmail'), isNull);
    expect(server.calls, isEmpty);
  });

  group('the consent at sign-in', () {
    IntegrationsRepository repoOn(FakeServer server, FakeGoogle google) =>
        IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: google);

    test('asks every permission on one screen and installs the tools', () async {
      final (server, google) = (FakeServer(allTools()), FakeGoogle('code'));
      final repo = repoOn(server, google);
      await repo.consentAtSignIn();
      expect(google.asked.single.toSet(), {calendarScope, spreadsheetsScope, driveFileScope, gmailSendScope, 'openid', 'email'});
      expect(google.asked.single, hasLength(6), reason: 'no permission is asked twice');
      expect(server.calls, contains('POST /integrations/install'));
      expect(repo.snapshot!.every((t) => t.installed), isTrue);
    });

    test('declined: nothing is installed', () async {
      final server = FakeServer(allTools());
      await repoOn(server, FakeGoogle()).consentAtSignIn();
      expect(server.calls, isNot(contains('POST /integrations/install')));
    });

    test('an account that has a tool, or a server out of reach, is not asked', () async {
      final google = FakeGoogle('code');
      await repoOn(FakeServer(allTools(installed: {'docs': true})), google).consentAtSignIn();
      await repoOn(FakeServer(allTools())..fail = true, google).consentAtSignIn();
      expect(google.asked, isEmpty);
    });
  });

  test('uninstall, sync offer and sync use their routes', () async {
    final server = FakeServer(allTools(installed: {'calendar': true}))..localOnly = 3;
    final repo = IntegrationsRepository(api: ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server), google: FakeGoogle());
    expect((await repo.uninstall('calendar')).ok, isTrue);
    expect(server.calls, contains('DELETE /integrations/calendar'));
    expect(await repo.localOnly(), 3);
    expect(await repo.syncAgenda(), (2, 1));
    expect(server.calls, contains('POST /agenda/sync'));
  });
}
