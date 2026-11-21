// The user's lists and notes (what Sora keeps with `daftar`), read and changed by hand: check items off, give them
// a due date (with a calendar reminder when it has a time), reorder them, search across lists. They live on the
// Sorarin server (`/notes`, sealed there), so the phone, computers and glasses all show the same.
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
      appBar: AppBar(
        title: const Text('Daftar & catatan'),
        actions: [IconButton(tooltip: 'Daftar baru', icon: const Icon(TablerIcons.plus), onPressed: _create)],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.search), hintText: 'Cari di semua daftar'),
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
                  const ListTile(title: Text('Belum ada daftar. Buat di sini, atau minta Sora: "tambah susu ke daftar belanja".')),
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
