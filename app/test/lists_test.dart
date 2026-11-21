import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/lists.dart';

/// The account's lists as the server holds them; `save` replaces one list, like `PUT /notes`.
class FakeNotes {
  final Map<String, List<Item>> data;
  final reminders = <String>[];
  FakeNotes(this.data);
  Future<Map<String, List<Item>>?> load() async => {for (final e in data.entries) e.key: [for (final i in e.value) i.copy()]};
  Future<bool> save(String name, List<Item> items) async {
    data[name] = [for (final i in items) i.copy()];
    return true;
  }

  Future<bool> remind(String title, DateTime at) async {
    reminders.add('$title @ ${at.toIso8601String()}');
    return true;
  }
}

List<String> texts(List<Item>? l) => [for (final i in l ?? <Item>[]) i.text];

void main() {
  notesTests();
  test('items read plain text and objects, and write plain text back when they are only text', () {
    final a = Item.fromJson('susu');
    final b = Item.fromJson({'text': 'kado', 'done': true, 'due': '2026-11-25T09:00'});
    expect((a.text, a.done, a.due), ('susu', false, null));
    expect((b.text, b.done, b.due), ('kado', true, DateTime(2026, 11, 25, 9)));
    expect(a.toJson(), 'susu');
    expect(b.toJson(), {'text': 'kado', 'done': true, 'due': '2026-11-25T09:00'});
    expect(Item.fromJson({'text': 'pajak', 'due': '2026-12-31'}).toJson(), {'text': 'pajak', 'due': '2026-12-31'}, reason: 'a date alone stays a date');
  });

  testWidgets('lists: open, add, check, edit, remove, delete list', (t) async {
    final n = FakeNotes({
      'belanja': [Item('susu'), Item('telur')],
      'todo': [],
    });
    await t.pumpWidget(MaterialApp(home: ListsPage(load: n.load, save: n.save, remind: n.remind)));
    await t.pumpAndSettle();
    expect(find.text('belanja'), findsOneWidget);
    expect(find.text('todo'), findsNothing, reason: 'an empty list is a deleted one');

    await t.tap(find.text('belanja'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'roti');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(texts(n.data['belanja']), ['susu', 'telur', 'roti']);

    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(n.data['belanja']!.first.done, isTrue);

    await t.tap(find.text('telur'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'telur ayam');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(texts(n.data['belanja']), ['susu', 'telur ayam', 'roti']);

    await t.drag(find.text('roti'), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(texts(n.data['belanja']), ['susu', 'telur ayam']);

    await t.tap(find.byTooltip('Hapus daftar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect(n.data['belanja'], isEmpty);
    expect(find.text('belanja'), findsNothing, reason: 'back on the overview, gone');
  });

  testWidgets('a new list starts empty and appears once it has an item', (t) async {
    final n = FakeNotes({});
    await t.pumpWidget(MaterialApp(home: ListsPage(load: n.load, save: n.save, remind: n.remind)));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Daftar baru'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Ide'); // the dialog's field, above the search
    await t.tap(find.text('Buat'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'kacamata murah');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(texts(n.data['ide']), ['kacamata murah'], reason: 'names are lowercase, like Sora keeps them');
  });

  testWidgets('search finds items across lists', (t) async {
    final n = FakeNotes({
      'belanja': [Item('susu'), Item('roti')],
      'todo': [Item('beli susu untuk ibu')],
    });
    await t.pumpWidget(MaterialApp(home: ListsPage(load: n.load, save: n.save, remind: n.remind)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'SUSU');
    await t.pumpAndSettle();
    expect(find.text('susu'), findsOneWidget);
    expect(find.text('beli susu untuk ibu'), findsOneWidget);
    expect(find.text('roti'), findsNothing);
  });

  testWidgets('setting a due time saves it and reminds then', (t) async {
    final n = FakeNotes({
      'todo': [Item('bayar listrik')],
    });
    await t.pumpWidget(MaterialApp(home: ListPage(name: 'todo', load: n.load, save: n.save, remind: n.remind)));
    await t.pumpAndSettle();
    final at = DateTime(2026, 11, 25, 9);
    await setDue(t.state<State<ListPage>>(find.byType(ListPage)), 0, at);
    await t.pumpAndSettle();
    expect(n.data['todo']!.first.due, at);
    expect(n.reminders, ['bayar listrik @ ${at.toIso8601String()}']);
    expect(find.textContaining('25'), findsWidgets, reason: 'the due date shows under the item');
  });
}

/// The account's notes as the server holds them (`/memos`).
class FakeMemos {
  final Map<String, Memo> data;
  FakeMemos(this.data);
  Future<Map<String, Memo>?> load() async => {for (final e in data.entries) e.key: e.value.copy()};
  Future<bool> save(String id, Memo? m) async {
    if (m == null) {
      data.remove(id);
    } else {
      data[id] = m.copy();
    }
    return true;
  }
}

void notesTests() {
  test('a memo reads and writes the server shape', () {
    final m = Memo.fromJson({'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect((m.title, m.body, m.pinned, m.updated), ('Ide', 'a\nb', true, 5));
    expect(m.toJson(), {'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect(Memo.fromJson({'body': 'x'}).toJson(), {'body': 'x', 'updated': 0});
  });

  testWidgets('notes: pinned first, search, write a new one, edit, delete', (t) async {
    final n = FakeMemos({
      'a': Memo(title: 'Rapat', body: 'budget Q1\nhire', updated: 1),
      'b': Memo(title: 'Ide', body: 'kacamata murah', updated: 2, pinned: true),
      'c': Memo(body: 'nomor parkir B2', updated: 3),
    });
    await t.pumpWidget(MaterialApp(home: NotesPage(load: n.load, save: n.save)));
    await t.pumpAndSettle();
    final titles = t.widgetList<ListTile>(find.byType(ListTile)).map((l) => (l.title as Text).data).toList();
    expect(titles, ['Ide', 'nomor parkir B2', 'Rapat'], reason: 'pinned on top, then newest; untitled shows its first line');

    await t.enterText(find.byType(TextField), 'hire');
    await t.pumpAndSettle();
    expect(find.text('Rapat'), findsOneWidget);
    expect(find.text('Ide'), findsNothing);
    await t.enterText(find.byType(TextField), '');
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Catatan baru'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), 'Belanja bulanan');
    await t.enterText(find.byType(TextField).at(1), 'beras 5kg\nminyak');
    await t.pageBack();
    await t.pumpAndSettle();
    final added = n.data.values.firstWhere((m) => m.title == 'Belanja bulanan');
    expect(added.body, 'beras 5kg\nminyak', reason: 'saved when leaving the editor');

    await t.tap(find.text('Rapat'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(1), 'budget Q1\nhire 2 orang');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(n.data['a']!.body, 'budget Q1\nhire 2 orang');

    await t.tap(find.text('Rapat'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Hapus catatan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect(n.data.containsKey('a'), isFalse);
    expect(find.text('Rapat'), findsNothing);
  });

  testWidgets('an empty new note is not saved', (t) async {
    final n = FakeMemos({});
    await t.pumpWidget(MaterialApp(home: NotesPage(load: n.load, save: n.save)));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Catatan baru'));
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(n.data, isEmpty);
  });

  testWidgets('to-do and notes are separate pages', (t) async {
    final todo = FakeNotes({
      'belanja': [Item('susu')],
    });
    await t.pumpWidget(MaterialApp(home: ListsPage(load: todo.load, save: todo.save, remind: todo.remind)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'To-do'), findsOneWidget);
    final notes = FakeMemos({'a': Memo(title: 'Ide', body: 'x', updated: 1)});
    await t.pumpWidget(MaterialApp(home: NotesPage(load: notes.load, save: notes.save)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Catatan'), findsOneWidget);
    expect(find.text('belanja'), findsNothing);
  });
}
