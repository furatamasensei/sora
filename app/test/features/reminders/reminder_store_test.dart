import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/features/reminders/data/reminder_store.dart';

void main() {
  test('nothing is read before anything is; marking read forgets ids that left', () async {
    SharedPreferences.setMockInitialValues({});
    const store = ReminderStore();
    expect(await store.seen(), isEmpty);
    await store.markRead(['a', 'b']);
    expect(await store.seen(), {'a', 'b'});
    await store.markRead(['b', 'c']);
    expect(await store.seen(), {'b', 'c'}, reason: 'a is gone from the list, so it is forgotten');
  });
}
