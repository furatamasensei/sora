import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/chat/openui/openui_view.dart';
import 'package:sora/features/chat/view/reply_text.dart';
import 'package:sora/features/library/view/deck_viewer.dart';
import 'package:sora/features/notes/data/notes_repository.dart';

import '../../support/fake_server.dart';

void main() {
  Future<List<(String, String)>> show(WidgetTester t, String src) async {
    final acts = <(String, String)>[];
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SingleChildScrollView(child: OpenUiView(src, onAction: (k, v) => acts.add((k, v)))),
        ),
      ),
    );
    await t.pump();
    return acts;
  }

  testWidgets('a card with a stat, a progress bar and a chart draws with the app widgets', (t) async {
    await show(t, '''
root = Card("Pengeluaran November", [total, bud, chart])
total = Stat("Total", "Rp1.240.000", "naik 8%")
bud = Progress("Anggaran makan", 0.82, "Rp820rb dari Rp1jt")
chart = BarChart(["Makan", "Transport"], [820000, 250000])
''');
    expect(find.text('Pengeluaran November'), findsOneWidget);
    expect(find.text('Rp1.240.000'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Makan'), findsOneWidget, reason: 'the chart axis label');
  });

  testWidgets('chips and a form send their answer to Sora', (t) async {
    final acts = await show(
      t,
      'root = Stack([pick, f])\npick = Chips(["Makan & Minum", "Belanja"])\n'
      'f = Form([amt], Button("Simpan", @ToAssistant("Anggaran makan jadi \$amt")))\namt = Input("amt", "Jumlah", "1000000")',
    );
    await t.tap(find.text('Belanja'));
    await t.enterText(find.byType(EditableText), '750000');
    await t.tap(find.text('Simpan'));
    expect(acts, [('send', 'Belanja'), ('send', 'Anggaran makan jadi 750000')]);
  });

  testWidgets('a block still streaming draws what is complete, unknown parts are left out', (t) async {
    await show(t, 'root = Card("Ringkasan", [a, b, x])\na = Stat("Total", "Rp5")\nx = Bogus("?")\nb = Stat("Rata');
    expect(find.text('Ringkasan'), findsOneWidget);
    expect(find.text('Rp5'), findsOneWidget);
    expect(find.text('?'), findsNothing);
  });

  test('the reply text and its UI block are told apart', () {
    expect(splitUi('Ini ringkasannya.\n```openui\nroot = Text("x")\n```\nMau dirinci?'), (
      'Ini ringkasannya.\n\nMau dirinci?',
      '\nroot = Text("x")\n',
    ));
    expect(splitUi('Sedang ditulis\n```openui\nroot = Ca').$2, '\nroot = Ca');
    expect(splitUi('tanpa ui').$2, isNull);
  });

  testWidgets('a place card shows its photo and opens Maps', (t) async {
    final acts = await show(
      t,
      'root = Card("Kopi Kenangan", [Button("Buka di Maps", @OpenUrl("https://maps.google.com/?cid=1"))], null, "https://lh3.googleusercontent.com/p#oleh=Budi%20S%2E")',
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Foto: Budi S.'), findsOneWidget, reason: 'the author is always credited');
    await t.tap(find.text('Buka di Maps'));
    expect(acts, [('url', 'https://maps.google.com/?cid=1')]);
  });

  testWidgets('a carousel puts cards side by side and scrolls sideways', (t) async {
    await show(t, '''root = Carousel([a, b, c])
a = Card("A", [])
b = Card("B", [])
c = Card("C", [])''');
    expect(
      find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      findsOneWidget,
    );
    expect(t.getTopLeft(find.text('B')).dy, t.getTopLeft(find.text('A')).dy, reason: 'same row');
    expect(t.getTopLeft(find.text('B')).dx, greaterThan(t.getTopLeft(find.text('A')).dx));
  });

  testWidgets('while streaming, children named but not written yet are skeletons; afterwards they are left out', (
    t,
  ) async {
    Future<void> draw(bool streaming) => t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: OpenUiView('root = Carousel([a, b, c])\na = Card("A", [])', onAction: (_, _) {}, streaming: streaming),
        ),
      ),
    );
    await draw(true);
    expect(find.text('A'), findsOneWidget);
    expect(find.byKey(const ValueKey('ou-skeleton')), findsNWidgets(2), reason: 'all three places at once');
    await draw(false);
    expect(
      find.byKey(const ValueKey('ou-skeleton')),
      findsNothing,
      reason: 'a name never written is a mistake, not a wait',
    );
  });

  testWidgets('a place without a photo keeps the layout and the Maps button', (t) async {
    final acts = await show(t, 'root = Place("Warung", "Jl. B", null, null, "https://maps.google.com/?cid=2")');
    expect(find.byIcon(TablerIcons.mapPin), findsOneWidget, reason: 'the placeholder');
    await t.tap(find.text('Buka di Maps'));
    expect(acts, [('url', 'https://maps.google.com/?cid=2')]);
  });

  testWidgets('a place skeleton is exactly the size of the place card it stands for', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: OpenUiView(
            'root = Carousel([a, b])\na = Place("Zink Kopi", "Jl. Raya Kediri", "★ 4,4 · 189 ulasan", null, "https://maps.google.com/?cid=1")',
            onAction: (_, _) {},
            streaming: true,
          ),
        ),
      ),
    );
    final real = t.getSize(find.ancestor(of: find.text('Zink Kopi'), matching: find.byType(Card)));
    final skel = t.getSize(find.descendant(of: find.byKey(const ValueKey('ou-skeleton')), matching: find.byType(Card)));
    expect(skel, real);
  });

  testWidgets('a carousel of one place draws that place full width, not in a sideways row', (t) async {
    await show(t, '''
root = Carousel([a])
a = Place("Candi Borobudur", "Magelang", "★ 4,8", null, "https://maps.google.com/?cid=3")
''');
    final card = find.ancestor(of: find.text('Candi Borobudur'), matching: find.byType(Card));
    expect(find.ancestor(of: card, matching: find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal)), findsNothing);
    expect(t.getSize(card).width, t.getSize(find.byType(OpenUiView)).width);
  });

  testWidgets('a deck card shows its cover, title and slide count, and opens the slides', (t) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final repo = NotesRepository(apiOn(ScriptedServer((_, _, _) => (404, {}))))
      ..remember('att:1', png)
      ..remember('att:2', png);
    await t.pumpWidget(
      RepositoryProvider<NotesRepository>.value(
        value: repo,
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: Scaffold(
            body: OpenUiView(
              'root = Deck("Rencana Q1", ["att:1", "att:2"], "https://docs.google.com/presentation/d/abc/edit")',
              onAction: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Rencana Q1'), findsOneWidget);
    expect(find.text('2 slide'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget, reason: 'the cover');
    await t.tap(find.text('Rencana Q1'));
    await t.pumpAndSettle();
    expect(find.byType(DeckViewer), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget, reason: 'the viewer starts at the first page');
  });

  testWidgets('a file card shows its name, first lines and opens the file', (t) async {
    final acts = <(String, String)>[];
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: OpenUiView(
            'root = File("docs", "Catatan Rapat", "https://docs.google.com/document/d/x/edit", ["Agenda rapat", "1. Anggaran"])',
            onAction: (k, v) => acts.add((k, v)),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Catatan Rapat'), findsOneWidget);
    expect(find.text('Agenda rapat'), findsOneWidget);
    await t.tap(find.text('Catatan Rapat'));
    expect(acts.single.$1, 'url');
    expect(acts.single.$2, 'https://docs.google.com/document/d/x/edit');
  });
  testWidgets('a picture the account stores (att:) draws and opens whole on tap', (t) async {
    final repo = NotesRepository(apiOn(ScriptedServer((_, _, _) => (404, {}))));
    repo.remember(
      'att:abc',
      base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='),
    );
    await t.pumpWidget(
      RepositoryProvider<NotesRepository>.value(
        value: repo,
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: Scaffold(body: SingleChildScrollView(child: OpenUiView('root = Image("att:abc", "Poster ulang tahun")', onAction: (_, _) {}))),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Poster ulang tahun'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await t.tap(find.byType(Image));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
}
