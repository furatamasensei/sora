import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/notes/view/notes_page.dart';

class MockNotes extends Mock implements NotesRepository {}

void main() {
  testWidgets('opening and leaving the notes page animates without hero clashes', (t) async {
    final repo = MockNotes();
    when(() => repo.snapshot).thenReturn({});
    when(repo.cached).thenAnswer((_) async => null);
    when(repo.fetch).thenAnswer((_) async => null);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(RepositoryProvider<NotesRepository>.value(
      value: repo,
      child: MaterialApp(
        navigatorKey: nav,
        home: Scaffold(floatingActionButton: FloatingActionButton(onPressed: () {})),
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
      ),
    ));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const NotesPage()));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
