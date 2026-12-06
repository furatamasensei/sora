import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/paging.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/chat/view/archive_page.dart';

import 'chat_cubit_test.dart' show FakeBridge;

class MockSessions extends Mock implements SessionsRepository {}

void main() {
  const archived = SessionSummary(
    id: 'a',
    title: 'Cari Kafe',
    updated: 1,
    device: 'HP',
    archived: true,
  );

  Future<MockSessions> pump(WidgetTester t) async {
    final repo = MockSessions();
    when(() => repo.pageSnapshot(archived: true)).thenReturn(const [archived]);
    when(() => repo.page(archived: true, cursor: null)).thenAnswer((_) async => const CursorPage([archived]));
    final chat = ChatCubit(bridge: FakeBridge(), events: const Stream.empty());
    addTearDown(chat.close);
    await t.pumpWidget(
      RepositoryProvider<SessionsRepository>.value(
        value: repo,
        child: BlocProvider<ChatCubit>.value(
          value: chat,
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            builder: (c, child) => withFlutterMaterial(c, child!),
            home: const ArchivePage(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return repo;
  }

  Future<void> menu(WidgetTester t) async {
    await t.tap(find.byIcon(TablerIcons.dotsVertical));
    await t.pumpAndSettle();
  }

  testWidgets('lists archived conversations by date, restore and delete in each row menu', (t) async {
    await pump(t);
    expect(find.text('Arsip'), findsOneWidget);
    expect(find.text('Cari Kafe'), findsOneWidget);
    await menu(t);
    expect(find.text('Pulihkan'), findsOneWidget);
    expect(find.text('Hapus'), findsOneWidget);
  });

  testWidgets('deleting asks first; cancelling changes nothing', (t) async {
    final repo = await pump(t);
    await menu(t);
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect(find.text('Hapus percakapan?'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    verifyNever(() => repo.delete(any()));
    expect(find.text('Cari Kafe'), findsOneWidget);
  });

  testWidgets('restoring unarchives the row', (t) async {
    final repo = await pump(t);
    when(() => repo.setArchived('a', false)).thenAnswer((_) async => true);
    await menu(t);
    await t.tap(find.text('Pulihkan'));
    await t.pumpAndSettle();
    verify(() => repo.setArchived('a', false)).called(1);
  });

  testWidgets('an empty archive says so', (t) async {
    final repo = MockSessions();
    when(() => repo.pageSnapshot(archived: true)).thenReturn(null);
    when(() => repo.page(archived: true, cursor: null)).thenAnswer((_) async => const CursorPage<SessionSummary>([]));
    final chat = ChatCubit(bridge: FakeBridge(), events: const Stream.empty());
    addTearDown(chat.close);
    await t.pumpWidget(
      RepositoryProvider<SessionsRepository>.value(
        value: repo,
        child: BlocProvider<ChatCubit>.value(
          value: chat,
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            builder: (c, child) => withFlutterMaterial(c, child!),
            home: const ArchivePage(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Belum ada percakapan diarsipkan.'), findsOneWidget);
  });
}
