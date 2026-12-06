import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/library/data/library_repository.dart';
import 'package:sora/features/library/view/deck_viewer.dart';
import 'package:sora/features/library/view/library_page.dart';
import 'package:sora/features/notes/data/notes_repository.dart';

import '../../support/fake_server.dart';

void main() {
  testWidgets('Library opens on Presentasi; a deck opens the viewer, Gambar keeps its pictures', (t) async {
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
    expect(DefaultTabController.of(t.element(find.byType(TabBar))).index, 0, reason: 'decks come first');
    expect(find.byKey(const ValueKey('deck-d1')), findsOneWidget, reason: 'the cover shows');

    await t.tap(find.byKey(const ValueKey('deck-d1')));
    await t.pumpAndSettle();
    expect(find.byType(DeckViewer), findsOneWidget);
    expect(find.text('Rencana Q1'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget, reason: 'the first page of two');

    // the app speaks Indonesian here, so the bar's tooltip is not "Back": tap the button itself
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(Tab, 'Gambar'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-a1')), findsOneWidget, reason: 'the pictures grid is still there');
  });
}
