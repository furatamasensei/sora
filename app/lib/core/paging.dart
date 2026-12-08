// Long lists arrive a page at a time: [Paged] reads the next one 600 dp before the end, never twice at once and
// never again after the last one, and a failed page keeps the rows already shown with an inline retry under them.
import 'dart:collection';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../l10n/l10n.dart';

/// A page as the server sends it: its rows, and the cursor for the next one (null at the end).
class CursorPage<T> {
  const CursorPage(this.items, {this.next});
  final List<T> items;
  final String? next;
}

/// How far above the end the next page starts loading.
const double pagedReach = 600;

/// One cursor-paged list.
class Paged<T> extends ChangeNotifier {
  Paged(this._fetch, {Object? Function(T)? keyOf}) : _keyOf = keyOf ?? ((row) => row);

  /// Reads one page after `cursor` (null: the first); null when it could not be read (offline, refused).
  final Future<CursorPage<T>?> Function(String? cursor) _fetch;

  /// What makes two rows the same one: a row listed twice shows once.
  final Object? Function(T row) _keyOf;

  final List<T> _items = [];
  final Set<Object?> _seen = {};
  String? _cursor;
  bool _hasMore = true;
  bool _loading = false, _failed = false, _disposed = false;

  List<T> get items => UnmodifiableListView(_items);

  /// A page is on its way (the footer's loader).
  bool get loading => _loading;

  /// The last page did not arrive: the footer offers a retry instead of loading on.
  bool get failed => _failed;

  /// Every row has been read.
  bool get done => !_hasMore && !_failed;

  /// Rows to show before the first page arrives (memory or disk), so a page opens with data and no spinner.
  void seed(Iterable<T> rows) {
    for (final row in rows) {
      if (_seen.add(_keyOf(row))) _items.add(row);
    }
    _notify();
  }

  /// Replaces the visible list from a fresh first-page snapshot (preserving pagination cursor and state).
  /// Skips notifying listeners when items, cursor, and status are identical to avoid redundant list rebuilds.
  void replace(CursorPage<T> page) {
    final next = <T>[];
    final seen = <Object?>{};
    for (final row in page.items) {
      if (seen.add(_keyOf(row))) next.add(row);
    }
    final nextHasMore = page.next != null;
    if (!_failed && _cursor == page.next && _hasMore == nextHasMore && _items.length == next.length) {
      var same = true;
      for (var i = 0; i < _items.length; i++) {
        if (_items[i] != next[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _items
      ..clear()
      ..addAll(next);
    _seen
      ..clear()
      ..addAll(seen);
    _cursor = page.next;
    _hasMore = nextHasMore;
    _failed = false;
    _notify();
  }

  /// Reads the first page again, replacing the rows only once it arrives (pull-to-refresh, and the drawer opening).
  Future<void> refresh({Future<CursorPage<T>?> Function()? loader}) async {
    if (_loading) return;
    _loading = true;
    _failed = false;
    _notify();
    final page = await (loader != null ? loader() : _fetch(null));
    _loading = false;
    if (page == null) {
      _failed = _items.isEmpty; // rows already known stay; the footer only complains when there are none
      _notify();
      return;
    }
    _items.clear();
    _seen.clear();
    _apply(page);
    _notify();
  }

  /// Reads the next page. One at a time, none after the end, and none while a retry is owed.
  Future<void> more() async {
    if (_loading || !_hasMore || _failed) return;
    _loading = true;
    _notify();
    final page = await _fetch(_cursor);
    _loading = false;
    if (page == null) {
      _failed = true;
    } else {
      _apply(page);
    }
    _notify();
  }

  /// Tries the page that failed again.
  Future<void> retry() async {
    if (!_failed) return;
    _failed = false;
    await more();
  }

  /// A row the page itself added (a new talk): at the top, where the server will list it next.
  void insertFirst(T row) {
    if (_seen.add(_keyOf(row))) _items.insert(0, row);
    _notify();
  }

  /// Rows the page changed or dropped (archived, deleted): in place, without a network round.
  void keepWhere(bool Function(T row) test) {
    _items.removeWhere((row) => !test(row));
    _seen
      ..clear()
      ..addAll(_items.map(_keyOf));
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// A page still on its way when the list left must not notify a disposed notifier.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _apply(CursorPage<T> page) {
    for (final row in page.items) {
      if (_seen.add(_keyOf(row))) _items.add(row);
    }
    _cursor = page.next;
    _hasMore = page.next != null;
  }
}

/// The list a [Paged] draws: its rows, a small loader while the next page comes, and a retry line when it failed.
/// [leading] sits above the first row (the drawer's pages) and [trailing] below the last one.
class PagedListView<T> extends StatelessWidget {
  const PagedListView({
    super.key,
    required this.paged,
    required this.itemBuilder,
    this.leading = const <Widget>[],
    this.trailing = const <Widget>[],
    this.padding,
    this.physics,
  });

  final Paged<T> paged;
  final Widget Function(BuildContext context, T row, int index) itemBuilder;
  final List<Widget> leading, trailing;
  final EdgeInsetsGeometry? padding;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: paged,
      builder: (context, _) {
        final rows = paged.items;
        final head = leading.length, body = rows.length;
        final footer = paged.loading || paged.failed ? 1 : 0;
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < pagedReach) paged.more();
            return false;
          },
          child: ListView.builder(
            padding: padding,
            physics: physics ?? const AlwaysScrollableScrollPhysics(),
            itemCount: head + body + trailing.length + footer,
            itemBuilder: (context, i) {
              if (i < head) return leading[i];
              if (i < head + body) return itemBuilder(context, rows[i - head], i - head);
              if (i < head + body + trailing.length) return trailing[i - head - body];
              return paged.loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Center(
                        child: TextButton.icon(
                          onPressed: paged.retry,
                          icon: const Icon(TablerIcons.refresh, size: 18),
                          label: Text(l.listRetry),
                        ),
                      ),
                    );
            },
          ),
        );
      },
    );
  }
}
