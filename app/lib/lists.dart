// To-do and notes, two pages, the same data Sora keeps (on the Sorarin server, sealed there, so the
// phone, computers and glasses all show the same):
// - To-do: checklists (Sora's `daftar`, `/notes`): check items off, due dates (a calendar reminder when it has a
//   time), reorder, search across lists.
// - Catatan: free-text notes (Sora's `catatan`, `/memos`): title + body of any length, pin, search.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'session.dart';
import 'settings.dart' show Readable;

/// One list item. On the server: plain text when it is only text (what older builds read), else
/// `{"text", "done"?, "due"?}` with `due` as local `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM`, the same as Sora writes.
class Item {
  Item(this.text, {this.done = false, this.due, this.dueHasTime = true});
  String text;
  bool done;
  DateTime? due;
  bool dueHasTime;

  factory Item.fromJson(Object? v) {
    if (v is Map) {
      final d = '${v['due'] ?? ''}';
      return Item('${v['text'] ?? ''}', done: v['done'] == true, due: DateTime.tryParse(d), dueHasTime: d.contains('T'));
    }
    return Item('$v');
  }

  Object toJson() {
    if (!done && due == null) return text;
    return {'text': text, if (done) 'done': true, if (due != null) 'due': dueText};
  }

  String get dueText {
    final d = due!;
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${d.year}-${two(d.month)}-${two(d.day)}';
    return dueHasTime ? '${date}T${two(d.hour)}:${two(d.minute)}' : date;
  }

  Item copy() => Item(text, done: done, due: due, dueHasTime: dueHasTime);
}

typedef LoadLists = Future<Map<String, List<Item>>?> Function();
typedef SaveList = Future<bool> Function(String name, List<Item> items);
typedef Remind = Future<bool> Function(String title, DateTime at);

/// The account's lists, or null when the server can't be reached.
Future<Map<String, List<Item>>?> loadNotes() async {
  final (status, data) = await api('GET', '/notes');
  if (status != 200 || data is! Map) return null;
  return {for (final e in data.entries) '${e.key}': [for (final i in (e.value as List? ?? const [])) Item.fromJson(i)]};
}

/// Replaces one list (an empty one is a deleted list).
Future<bool> saveNote(String name, List<Item> items) async =>
    (await api('PUT', '/notes', body: {name: [for (final i in items) i.toJson()]})).$1 == 200;

/// A Google Calendar event that notifies at `at` (needs the calendar connected; false otherwise).
Future<bool> remindCalendar(String title, DateTime at) async {
  String iso(DateTime t) {
    final o = t.timeZoneOffset;
    String two(int n) => n.abs().toString().padLeft(2, '0');
    final s = t.toIso8601String().split('.').first;
    return '$s${o.isNegative ? '-' : '+'}${two(o.inHours)}:${two(o.inMinutes % 60)}';
  }

  final (status, _) = await api('POST', '/calendar/events', body: {
    'summary': title,
    'start': {'dateTime': iso(at)},
    'end': {'dateTime': iso(at.add(const Duration(minutes: 10)))},
    'reminders': {
      'useDefault': false,
      'overrides': [
        {'method': 'popup', 'minutes': 0},
      ],
    },
  });
  return status == 200;
}

/// Sets item `i`'s due time in an open [ListPage] (the pickers are the UI's way; tests come in here).
@visibleForTesting
Future<void> setDue(State<ListPage> page, int i, DateTime? at, {bool withTime = true}) =>
    (page as _ListPageState)._setDue(i, at, withTime);

String _dueLabel(Item i) {
  final d = i.due!;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}${i.dueHasTime ? ' ${two(d.hour)}:${two(d.minute)}' : ''}';
}

class ListsPage extends StatefulWidget {
  const ListsPage({super.key, this.load = loadNotes, this.save = saveNote, this.remind = remindCalendar});
  final LoadLists load;
  final SaveList save;
  final Remind remind;

  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  Map<String, List<Item>>? _lists;
  bool _failed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final l = await widget.load();
    if (!mounted) return;
    setState(() {
      _failed = l == null;
      if (l != null) _lists = l;
    });
  }

  Future<void> _open(String name) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ListPage(name: name, load: widget.load, save: widget.save, remind: widget.remind)),
    );
    await _reload();
  }

  Future<void> _create() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Daftar baru'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'mis. belanja, todo, catatan'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Buat')),
        ],
      ),
    );
    final n = name?.trim().toLowerCase() ?? '';
    if (n.isNotEmpty) await _open(n);
  }

  @override
  Widget build(BuildContext context) {
    final lists = (_lists ?? {}).entries.where((e) => e.value.isNotEmpty).toList();
    final q = _query.trim().toLowerCase();
    final hits = [
      for (final e in lists)
        for (final i in e.value)
          if (q.isNotEmpty && i.text.toLowerCase().contains(q)) (e.key, i),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('To-do')),
      floatingActionButton: FloatingActionButton(tooltip: 'Daftar baru', onPressed: _create, child: const Icon(TablerIcons.plus)),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.search), hintText: 'Cari di semua to-do'),
              ),
              const SizedBox(height: 8),
              if (_failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (q.isNotEmpty) ...[
                if (hits.isEmpty) const ListTile(title: Text('Tidak ada yang cocok.')),
                for (final (list, i) in hits)
                  ListTile(
                    leading: Icon(i.done ? TablerIcons.squareCheck : TablerIcons.square),
                    title: Text(i.text),
                    subtitle: Text(list),
                    onTap: () => _open(list),
                  ),
              ] else ...[
                if (_lists != null && lists.isEmpty)
                  const ListTile(title: Text('Belum ada to-do. Buat di sini, atau minta Sora: "tambah susu ke daftar belanja".')),
                for (final e in lists)
                  ListTile(
                    leading: const Icon(TablerIcons.list),
                    title: Text(e.key),
                    trailing: Text('${e.value.where((i) => !i.done).length}/${e.value.length}'),
                    onTap: () => _open(e.key),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ListPage extends StatefulWidget {
  const ListPage({super.key, required this.name, this.load = loadNotes, this.save = saveNote, this.remind = remindCalendar});
  final String name;
  final LoadLists load;
  final SaveList save;
  final Remind remind;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  List<Item> _items = [];
  final _add = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final l = await widget.load();
    if (mounted && l != null) setState(() => _items = l[widget.name] ?? []);
  }

  /// Saves the list with `change` applied to the latest copy from the server, so a change made meanwhile on
  /// another device (or by Sora) is kept. Items are matched by text there.
  Future<void> _change(void Function(List<Item>) change) async {
    final latest = (await widget.load())?[widget.name] ?? [for (final i in _items) i.copy()];
    change(latest);
    final ok = await widget.save(widget.name, latest);
    if (!mounted) return;
    if (ok) {
      setState(() => _items = latest);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gagal menyimpan ke server')));
      await _reload();
    }
  }

  /// The item in `l` that is `item` (same text), or null when it is gone meanwhile.
  Item? _same(List<Item> l, Item item) => l.where((x) => x.text == item.text).firstOrNull;

  Future<void> _addItem() async {
    final t = _add.text.trim();
    if (t.isEmpty) return;
    _add.clear();
    await _change((l) => l.add(Item(t)));
  }

  Future<void> _toggle(Item item) => _change((l) {
    final x = _same(l, item);
    if (x != null) x.done = !x.done;
  });

  Future<void> _edit(Item item) async {
    final c = TextEditingController(text: item.text);
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah'),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Simpan')),
        ],
      ),
    );
    final v = t?.trim() ?? '';
    if (v.isEmpty || v == item.text) return;
    await _change((l) => _same(l, item)?.text = v);
  }

  Future<void> _pickDue(int i) async {
    final item = _items[i];
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: item.due ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(item.due ?? now));
    final at = time == null ? day : DateTime(day.year, day.month, day.day, time.hour, time.minute);
    await _setDue(i, at, time != null);
  }

  Future<void> _setDue(int i, DateTime? at, bool withTime) async {
    final item = _items[i];
    await _change((l) {
      final x = _same(l, item);
      if (x == null) return;
      x.due = at;
      x.dueHasTime = withTime;
    });
    if (at != null && withTime && at.isAfter(DateTime(2000))) {
      final ok = await widget.remind(item.text, at);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tenggat disimpan. Hubungkan Google Calendar di Perangkat & izin untuk pengingatnya.')),
        );
      }
    }
  }

  Future<void> _remove(Item item) async {
    setState(() => _items.remove(item)); // Dismissible needs it gone from the tree right away
    await _change((l) => l.removeWhere((x) => x.text == item.text));
  }

  Future<void> _reorder(int from, int to) async {
    if (to > from) to--;
    final moved = _items[from];
    setState(() => _items.insert(to, _items.removeAt(from)));
    await _change((l) {
      final x = _same(l, moved);
      if (x == null) return;
      l.remove(x);
      l.insert(to.clamp(0, l.length), x);
    });
  }

  Future<void> _deleteList() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus daftar "${widget.name}"?'),
        content: const Text('Semua isinya ikut terhapus di semua perangkat.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (yes != true) return;
    if (await widget.save(widget.name, []) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [IconButton(tooltip: 'Hapus daftar', icon: const Icon(TablerIcons.trash), onPressed: _deleteList)],
      ),
      body: Readable(
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _reload,
                child: ReorderableListView(
                  onReorder: _reorder,
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Dismissible(
                        key: ValueKey('$i:${_items[i].text}'),
                        onDismissed: (_) => _remove(_items[i]),
                        background: Container(color: theme.colorScheme.errorContainer),
                        child: ListTile(
                          leading: Checkbox(value: _items[i].done, onChanged: (_) => _toggle(_items[i])),
                          title: Text(
                            _items[i].text,
                            style: _items[i].done ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
                          ),
                          subtitle: _items[i].due == null ? null : Text(_dueLabel(_items[i])),
                          trailing: IconButton(
                            tooltip: 'Tenggat',
                            icon: Icon(_items[i].due == null ? TablerIcons.calendarPlus : TablerIcons.calendarEvent),
                            onPressed: () => _pickDue(i),
                          ),
                          onTap: () => _edit(_items[i]),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: TextField(
                  controller: _add,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addItem(),
                  decoration: InputDecoration(
                    hintText: 'Tambah…',
                    suffixIcon: IconButton(tooltip: 'Tambah', icon: const Icon(TablerIcons.send), onPressed: _addItem),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One free-text note. On the server: `{title?, body, pinned?, updated}` (`updated` in Unix seconds).
class Memo {
  Memo({this.title = '', this.body = '', this.pinned = false, this.updated = 0});
  String title;
  String body;
  bool pinned;
  int updated;

  factory Memo.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Memo(
      title: '${m['title'] ?? ''}',
      body: '${m['body'] ?? ''}',
      pinned: m['pinned'] == true,
      updated: (m['updated'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object> toJson() => {if (title.isNotEmpty) 'title': title, 'body': body, if (pinned) 'pinned': true, 'updated': updated};

  Memo copy() => Memo(title: title, body: body, pinned: pinned, updated: updated);

  /// The title, else the body's first line.
  String get heading => title.isNotEmpty ? title : body.split('\n').first;
}

typedef LoadMemos = Future<Map<String, Memo>?> Function();
typedef SaveMemo = Future<bool> Function(String id, Memo? memo);

Future<Map<String, Memo>?> fetchMemos() async {
  final (status, data) = await api('GET', '/memos');
  if (status != 200 || data is! Map) return null;
  return {for (final e in data.entries) '${e.key}': Memo.fromJson(e.value)};
}

/// Saves one note; null deletes it.
Future<bool> putMemo(String id, Memo? memo) async => (await api('PUT', '/memos', body: {id: memo?.toJson()})).$1 == 200;

class NotesPage extends StatefulWidget {
  const NotesPage({super.key, this.load = fetchMemos, this.save = putMemo});
  final LoadMemos load;
  final SaveMemo save;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  Map<String, Memo>? _memos;
  bool _failed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final m = await widget.load();
    if (!mounted) return;
    setState(() {
      _failed = m == null;
      if (m != null) _memos = m;
    });
  }

  Future<void> _open(String? id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => NoteEditor(id: id, memo: id == null ? null : _memos?[id], save: widget.save)),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final words = _query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shown = (_memos ?? {}).entries.where((e) {
      final hay = '${e.value.title} ${e.value.body}'.toLowerCase();
      return words.every(hay.contains);
    }).toList()
      ..sort((a, b) => a.value.pinned != b.value.pinned ? (a.value.pinned ? -1 : 1) : b.value.updated.compareTo(a.value.updated));
    return Scaffold(
      appBar: AppBar(title: const Text('Catatan')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Catatan baru',
        onPressed: () => _open(null),
        child: const Icon(TablerIcons.pencilPlus),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.search), hintText: 'Cari di catatan'),
              ),
              const SizedBox(height: 8),
              if (_failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (_memos != null && _memos!.isEmpty)
                const ListTile(title: Text('Belum ada catatan. Tulis di sini, atau minta Sora: "catat ide ini…".')),
              if (_memos != null && _memos!.isNotEmpty && shown.isEmpty) const ListTile(title: Text('Tidak ada yang cocok.')),
              for (final e in shown)
                ListTile(
                  leading: Icon(e.value.pinned ? TablerIcons.pinFilled : TablerIcons.note),
                  title: Text(e.value.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    e.value.title.isNotEmpty ? e.value.body : e.value.body.split('\n').skip(1).join(' '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _open(e.key),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Writes one note; it is saved when leaving the page (an empty new note is dropped).
class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, this.id, this.memo, this.save = putMemo});
  final String? id;
  final Memo? memo;
  final SaveMemo save;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final _title = TextEditingController(text: widget.memo?.title ?? '');
  late final _body = TextEditingController(text: widget.memo?.body ?? '');
  late bool _pinned = widget.memo?.pinned ?? false;
  bool _deleted = false;

  /// A new note's id, unique across devices: the time in milliseconds.
  late final String _id = widget.id ?? 'n${DateTime.now().millisecondsSinceEpoch}';

  Future<void> _saveIfChanged() async {
    if (_deleted) return;
    final (t, b) = (_title.text.trim(), _body.text.trimRight());
    final old = widget.memo;
    if (old == null && t.isEmpty && b.isEmpty) return;
    if (old != null && old.title == t && old.body == b && old.pinned == _pinned) return;
    final m = Memo(title: t, body: b, pinned: _pinned, updated: DateTime.now().millisecondsSinceEpoch ~/ 1000);
    await widget.save(_id, m);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus catatan ini?'),
        content: const Text('Terhapus di semua perangkat.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (yes != true) return;
    _deleted = true;
    if (widget.id != null) await widget.save(widget.id!, null);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      await _saveIfChanged();
      if (context.mounted) Navigator.of(context).pop();
    },
    child: Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: _pinned ? 'Lepas sematan' : 'Sematkan',
            icon: Icon(_pinned ? TablerIcons.pinFilled : TablerIcons.pin),
            onPressed: () => setState(() => _pinned = !_pinned),
          ),
          if (widget.id != null) IconButton(tooltip: 'Hapus catatan', icon: const Icon(TablerIcons.trash), onPressed: _delete),
        ],
      ),
      body: Readable(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              TextField(
                controller: _title,
                style: Theme.of(context).textTheme.titleLarge,
                decoration: const InputDecoration(hintText: 'Judul', border: InputBorder.none),
              ),
              Expanded(
                child: TextField(
                  controller: _body,
                  autofocus: widget.memo == null,
                  maxLines: null,
                  expands: true,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(hintText: 'Tulis catatan…', border: InputBorder.none),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
