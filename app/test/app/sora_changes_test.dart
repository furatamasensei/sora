import 'package:flutter_test/flutter_test.dart';
import 'package:sora/app/services.dart';

void main() {
  test('a reply whose tools touched the calendar and lists ends with a changed event for each', () async {
    final out = await soraChanges(
      Stream.fromIterable([
        (kind: 'activity', text: 'activity.calendar'),
        (kind: 'activity', text: 'activity.lists'),
        (kind: 'activity', text: 'activity.calendar'),
        (kind: 'done', text: 'Beres'),
        (kind: 'done', text: 'no tools this time'),
      ]),
    ).toList();
    expect(out.where((e) => e.kind == 'changed').map((e) => e.text), ['agenda', 'todo']);
    expect(out.last, (kind: 'done', text: 'no tools this time'));
  });
}
