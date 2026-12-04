import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/byok/data/byok_repository.dart';

import '../../support/fake_server.dart';
import 'byok_store.dart';

void main() {
  test('byok: a key is saved, routed and removed, and the snapshot follows every answer', () async {
    final store = ByokStore();
    final repo = ByokRepository(apiOn(ScriptedServer(store.handle)));

    expect(repo.snapshot, isNull);
    expect(await repo.fetch(), isTrue);
    expect(repo.snapshot!.keys.single.name, 'OpenAI');
    expect(repo.snapshot!.keys.single.last4, '9f3a');
    expect(repo.snapshot!.routes, isEmpty);
    expect(repo.snapshot!.forCapability('stt').single.id, 'openai');
    expect(repo.snapshot!.forCapability('tts').single.id, 'openai');

    final added = await repo.add('anthropic', 'sk-ant-4242');
    expect(added.ok, isTrue);
    expect(repo.snapshot!.keys.map((k) => k.last4), contains('4242'));
    expect(repo.snapshot!.forCapability('chat').map((p) => p.id), containsAll(['openai', 'anthropic']));
    expect(repo.snapshot!.forCapability('stt').map((p) => p.id), isNot(contains('anthropic')));

    final refused = await repo.add('openai', 'bad');
    expect(refused.status, 400);
    expect(repo.snapshot!.keys.length, 2, reason: 'a refused key changes nothing');

    await repo.setRoute('chat', 'anthropic', model: 'claude-3-5-haiku-latest');
    expect(repo.snapshot!.routes['chat']!.model, 'claude-3-5-haiku-latest');
    expect(repo.snapshot!.chatOnOwnKey, isTrue);
    await repo.setRoute('chat', null);
    expect(repo.snapshot!.chatOnOwnKey, isFalse);

    expect(await repo.models('openai'), ['gpt-4o-mini', 'gpt-4.1']);

    final removed = await repo.remove('openai');
    expect(removed.ok, isTrue);
    expect(repo.snapshot!.key('openai'), isNull);

    repo.forget();
    expect(repo.snapshot, isNull);
  });
}
