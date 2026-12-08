import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/paging.dart';

void main() {
  test('one page in flight at a time, and none after the end', () async {
    final asked = <String?>[];
    final gate = Completer<void>();
    final paged = Paged<int>((cursor) async {
      asked.add(cursor);
      await gate.future;
      return cursor == null ? const CursorPage([1, 2], next: '2') : const CursorPage([3], next: null);
    });
    final first = paged.more();
    await paged.more(); // ignored: one is on its way
    gate.complete();
    await first;
    expect(asked, [null]);
    await paged.more();
    expect(asked, [null, '2'], reason: 'the next page is asked for with the cursor');
    expect(paged.done, isTrue);
    await paged.more();
    expect(asked, hasLength(2), reason: 'nothing after the last page');
  });

  test('a row listed twice shows once', () async {
    final paged = Paged<int>((cursor) async => cursor == null ? const CursorPage([1, 2], next: 'x') : const CursorPage([2, 3]));
    await paged.more();
    await paged.more();
    expect(paged.items, [1, 2, 3]);
  });

  test('a failed page keeps the rows and waits for the retry', () async {
    var fail = true;
    final paged = Paged<int>((cursor) async => fail ? null : const CursorPage([1]));
    await paged.more();
    expect(paged.failed, isTrue);
    expect(paged.loading, isFalse);
    await paged.more();
    expect(paged.items, isEmpty, reason: 'no retry until one is asked for');
    fail = false;
    await paged.retry();
    expect(paged.failed, isFalse);
    expect(paged.items, [1]);
  });

  test('the cache seeds the first frame; a refresh replaces it once it arrives', () async {
    CursorPage<int>? rows = const CursorPage([3, 4]);
    final paged = Paged<int>((cursor) async => rows);
    paged.seed([1, 2]);
    expect(paged.items, [1, 2]);
    await paged.refresh();
    expect(paged.items, [3, 4]);
    // a refresh that cannot read keeps what the list shows
    rows = null;
    await paged.refresh();
    expect(paged.items, [3, 4]);
  });

  test('a new row goes first and a dropped one leaves at once', () async {
    final paged = Paged<int>((cursor) async => const CursorPage([]))..seed([1, 2]);
    paged.insertFirst(9);
    expect(paged.items, [9, 1, 2]);
    paged.keepWhere((x) => x != 1);
    expect(paged.items, [9, 2]);
  });

  testWidgets('the next page loads as the end comes into reach', (t) async {
    var calls = 0;
    final paged = Paged<int>((cursor) async {
      calls++;
      final from = cursor == null ? 0 : 100;
      return CursorPage([for (var i = 0; i < 40; i++) from + i], next: cursor == null ? 'more' : null);
    });
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: Scaffold(
          body: PagedListView<int>(
            paged: paged,
            itemBuilder: (context, row, i) => SizedBox(height: 60, child: Text('$row')),
          ),
        ),
      ),
    );
    await paged.more();
    await t.pumpAndSettle();
    expect(calls, 1);
    await t.drag(find.byType(ListView), const Offset(0, -4000));
    await t.pumpAndSettle();
    expect(calls, 2, reason: 'the end came within 600 dp');
    expect(paged.items.length, 80, reason: 'the second page joined the first');
  });

  testWidgets('a failed page shows a retry under the rows', (t) async {
    var fail = true;
    final paged = Paged<int>((cursor) async => fail ? null : const CursorPage([1]));
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: Scaffold(
          body: PagedListView<int>(
            paged: paged,
            itemBuilder: (context, row, i) => SizedBox(height: 60, child: Text('$row')),
          ),
        ),
      ),
    );
    await paged.more();
    await t.pumpAndSettle();
    expect(find.text('Coba lagi'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Coba lagi'));
    await t.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Coba lagi'), findsNothing);
  });

  test('replace skips notifying listeners when items and cursor are identical', () {
    final paged = Paged<int>((_) async => null);
    var notifications = 0;
    paged.addListener(() => notifications++);

    paged.replace(const CursorPage([1, 2], next: 'c1'));
    expect(notifications, 1);

    paged.replace(const CursorPage([1, 2], next: 'c1'));
    expect(notifications, 1, reason: 'identical snapshot must not trigger rebuild');

    paged.replace(const CursorPage([1, 2], next: 'c2'));
    expect(notifications, 2, reason: 'changed cursor must notify');

    paged.replace(const CursorPage([1, 3], next: 'c2'));
    expect(notifications, 3, reason: 'changed row must notify');
  });
}
