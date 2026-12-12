import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/library/data/library_repository.dart';
import 'package:sora/features/library/view/deck_viewer.dart';
import 'package:sora/features/library/view/library_page.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/viewer/viewer_panel.dart';

import '../../support/fake_server.dart';

void main() {
  testWidgets('Library opens on Gambar; Presentasi\'s deck opens the viewer', (t) async {
    final api = apiOn(
      ScriptedServer((method, path, _) {
        if (path.contains('kind=presentation')) {
          return (
            200,
            {
              'items': [
                {
                  'id': 'd1',
                  'title': 'Rencana Q1',
                  'url': 'https://docs.google.com/presentation/d/d1/edit',
                  'slides': ['s1', 's2'],
                  'created': 100,
                },
              ],
            },
          );
        }
        return (
          200,
          {
            'items': [
              {'id': 'a1', 'created': 99},
            ],
          },
        );
      }),
    );
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final notes = NotesRepository(api)
      ..remember('att:s1', png)
      ..remember('att:a1', png);
    await t.pumpWidget(
      RepositoryProvider<LibraryRepository>.value(
        value: LibraryRepository(api),
        child: RepositoryProvider<NotesRepository>.value(
          value: notes,
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            home: const LibraryPage(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.widgetWithText(Tab, 'Presentasi'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Gambar'), findsOneWidget);
    expect(DefaultTabController.of(t.element(find.byType(TabBar))).index, 0, reason: 'pictures come first');
    expect(find.byKey(const ValueKey('picture-a1')), findsOneWidget, reason: 'the pictures grid opens first');

    await t.tap(find.widgetWithText(Tab, 'Presentasi'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('deck-d1')), findsOneWidget, reason: 'the cover shows');

    await t.tap(find.byKey(const ValueKey('deck-d1')));
    await t.pumpAndSettle();
    expect(find.byType(DeckViewer), findsOneWidget);
    expect(find.text('Rencana Q1'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget, reason: 'the first page of two');
  });

  testWidgets('Dokumen lists the files Sora made and opens one in the viewer', (t) async {
    final api = apiOn(
      ScriptedServer((method, path, _) {
        if (path.contains('kind=document')) {
          return (
            200,
            {
              'items': [
                {'id': 'f2', 'tool': 'docs', 'name': 'Notulen rapat', 'url': 'https://docs.google.com/document/d/f2/edit', 'created': 200},
                {'id': 'f1', 'tool': 'sheets', 'name': 'Anggaran', 'url': 'https://docs.google.com/spreadsheets/d/f1/edit', 'created': 100},
              ],
              'next_cursor': null,
            },
          );
        }
        return (200, {'items': <Object>[]});
      }),
    );
    await t.pumpWidget(
      RepositoryProvider<LibraryRepository>.value(
        value: LibraryRepository(api),
        child: RepositoryProvider<NotesRepository>.value(
          value: NotesRepository(api),
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            home: const LibraryPage(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.widgetWithText(Tab, 'Dokumen'));
    await t.pumpAndSettle();
    final first = t.getTopLeft(find.byKey(const ValueKey('document-f2')));
    final second = t.getTopLeft(find.byKey(const ValueKey('document-f1')));
    expect(first.dy, lessThan(second.dy), reason: 'newest first');

    await t.tap(find.byKey(const ValueKey('document-f2')));
    await t.pumpAndSettle();
    expect(find.byType(ViewerPage), findsOneWidget);
    expect(find.text('Notulen rapat'), findsOneWidget);
  });

  testWidgets('Dokumen shows the empty state when Sora made no file', (t) async {
    final api = apiOn(ScriptedServer((method, path, _) => (200, {'items': <Object>[]})));
    await t.pumpWidget(
      RepositoryProvider<LibraryRepository>.value(
        value: LibraryRepository(api),
        child: RepositoryProvider<NotesRepository>.value(
          value: NotesRepository(api),
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            home: const LibraryPage(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(Tab, 'Dokumen'));
    await t.pumpAndSettle();
    expect(find.text('Belum ada dokumen'), findsOneWidget);
  });
}
