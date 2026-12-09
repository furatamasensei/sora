// Draws a parsed OpenUI Lang block with the app's own widgets (theme colours, Material components). Unknown
// components, missing references and wrong arguments are left out quietly: the block may still be streaming.
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/image_actions.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../l10n/l10n.dart';
import '../../integrations/view/widgets/tool_tile.dart';
import '../../library/view/deck_viewer.dart';
import '../../notes/data/notes_repository.dart';
import 'openui_lang.dart';

/// What a tapped action asks of the chat: send a message to Sora, or open a link.
typedef OuAction = void Function(String kind, String value);

class OpenUiView extends StatefulWidget {
  const OpenUiView(this.source, {super.key, required this.onAction, this.streaming = false, this.cacheImages = true});
  final String source;
  final OuAction onAction;

  /// The block is still arriving: a child named but not written yet is drawn as a skeleton, so a list whose length
  /// is known shows all its places at once instead of growing one by one.
  final bool streaming;

  /// False in the plugin-free assistant card engine so network images bypass `path_provider`.
  final bool cacheImages;

  @override
  State<OpenUiView> createState() => _OpenUiViewState();
}

class _OpenUiViewState extends State<OpenUiView> {
  late OuProgram _p = parseOpenUi(widget.source);

  /// `$variables`: form fields and `@Set`.
  final _vars = <String, String>{};

  @override
  void didUpdateWidget(OpenUiView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) _p = parseOpenUi(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    final root = _p.root;
    if (root == null) return const SizedBox.shrink();
    return _node(_p.statements[root]) ?? const SizedBox.shrink();
  }

  // --- values ---

  OuValue? _v(OuValue? v) => v == null ? null : _p.resolve(v);

  OuValue? _arg(OuCall c, int i) => i < c.args.length ? _v(c.args[i]) : null;

  String? _str(OuCall c, int i) => switch (_arg(c, i)) {
    OuStr(:final v) => _fill(v),
    OuNum(:final v) => '$v',
    OuVar(:final name) => _vars[name] ?? '',
    _ => null,
  };

  double? _num(OuCall c, int i) => switch (_arg(c, i)) {
    OuNum(:final v) => v.toDouble(),
    OuStr(:final v) => double.tryParse(v),
    _ => null,
  };

  List<OuValue> _list(OuCall c, int i) => switch (_arg(c, i)) {
    OuList(:final items) => [for (final x in items) ?_v(x)],
    _ => const [],
  };

  List<String> _strings(OuCall c, int i) => [
    for (final x in _list(c, i))
      if (x is OuStr) _fill(x.v) else if (x is OuNum) '${x.v}',
  ];

  List<double> _nums(OuCall c, int i) => [
    for (final x in _list(c, i))
      if (x is OuNum) x.v.toDouble(),
  ];

  /// `$name` in a text becomes that field's value.
  String _fill(String s) => s.replaceAllMapped(RegExp(r'\$([A-Za-z_][A-Za-z0-9_]*)'), (m) => _vars[m[1]] ?? m[0]!);

  List<Widget> _kids(OuCall c, int i) => [
    if (_arg(c, i) case OuList(:final items))
      for (final x in items)
        if (x is OuRef && _v(x) == null && widget.streaming) _skeleton(c.name) else ?_node(x),
  ];

  /// A photo's place when there is none (or it failed to load): the layout stays the same.
  Widget _noPhoto(double height) {
    final s = Theme.of(context).colorScheme;
    return Container(
      height: height,
      color: s.surfaceContainerHighest,
      child: Icon(TablerIcons.mapPin, size: 32, color: s.onSurfaceVariant),
    );
  }

  /// Where a component will be once it has arrived: in a carousel a place card drawn with the very same layout (grey
  /// bars over its text), so nothing moves when the real one replaces it; elsewhere a plain grey block.
  Widget _skeleton(String parent) {
    if (parent == 'Carousel') {
      return KeyedSubtree(
        key: const ValueKey('ou-skeleton'),
        child: _place(
          context.l10n.chatPlaceNamePlaceholder,
          context.l10n.chatPlaceAddressPlaceholder,
          context.l10n.chatPlaceInfoPlaceholder,
          null,
          null,
          skeleton: true,
        ),
      );
    }
    return Container(
      key: const ValueKey('ou-skeleton'),
      height: 72,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }

  /// One place, always the same layout so a row of them lines up: photo (or its placeholder), name, info, address in
  /// two lines, and the Maps button. `skeleton`: the same boxes, its texts hidden under grey bars.
  Widget _place(String name, String? addr, String? info, String? photo, String? maps, {bool skeleton = false}) {
    final t = Theme.of(context);
    final fill = t.colorScheme.surfaceContainerHighest;
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    Widget line(String text, TextStyle? style, int lines) {
      final w = Text(
        text,
        style: skeleton ? style?.copyWith(color: Colors.transparent) : style,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
      );
      if (!skeleton) return w;
      return Align(
        alignment: Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(6)),
          child: w,
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          skeleton
              ? Container(height: 150, color: fill)
              : photo != null
              ? _photo(photo, height: 150, radius: 0)
              : _noPhoto(150),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                line(name, t.textTheme.titleMedium, 1),
                line(info ?? '', muted, 1),
                SizedBox(
                  // two lines tall even when the address needs one
                  height: MediaQuery.textScalerOf(context).scale((muted?.fontSize ?? 12) * (muted?.height ?? 1.34) * 2),
                  child: Align(alignment: Alignment.topLeft, child: line(addr ?? '', muted, 2)),
                ),
                const SizedBox(height: 4),
                FilledButton.tonal(
                  onPressed: !skeleton && maps != null && maps.startsWith('https://')
                      ? () => widget.onAction('url', maps)
                      : null,
                  child: Text(
                    context.l10n.chatOpenInMaps,
                    style: skeleton ? const TextStyle(color: Colors.transparent) : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- actions ---

  void _run(OuValue? a) {
    final v = _v(a);
    if (v is OuList) {
      for (final x in v.items) {
        _run(x);
      }
      return;
    }
    if (v is! OuCall) return;
    switch (v.name) {
      case 'ToAssistant':
        final m = _str(v, 0);
        if (m != null && m.trim().isNotEmpty) widget.onAction('send', m);
      case 'OpenUrl':
        final u = _str(v, 0);
        if (u != null && (u.startsWith('https://') || u.startsWith('http://'))) widget.onAction('url', u);
      case 'Set':
        if (_arg(v, 0) case OuVar(:final name)) setState(() => _vars[name] = _str(v, 1) ?? '');
      case 'Action':
        _run(_arg(v, 0));
    }
  }

  // --- components ---

  Widget? _node(OuValue? raw) {
    final v = _v(raw);
    if (v is OuStr) return Text(_fill(v.v));
    if (v is! OuCall || v.action) return null;
    final t = Theme.of(context);
    final c = v;
    switch (c.name) {
      case 'Stack':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: _kids(c, 0));
      case 'Row':
        return Wrap(spacing: 12, runSpacing: 12, children: _kids(c, 0));
      case 'Carousel':
        // cards side by side, scrolled sideways; the row's tallest card sets the height of all. One card: full width
        final kids = _kids(c, 0);
        if (kids.length == 1) return kids.single;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [for (final k in kids) SizedBox(width: 260, child: k)],
            ),
          ),
        );
      case 'Card':
        final title = _str(c, 0), sub = _str(c, 2), image = _str(c, 3);
        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (image != null) _photo(image, height: 160, radius: 0),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (title != null) Text(title, style: t.textTheme.titleMedium),
                    if (sub != null)
                      Text(sub, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ..._kids(c, 1),
                  ],
                ),
              ),
            ],
          ),
        );
      case 'Deck':
        final title = _str(c, 0), images = _strings(c, 1), url = _str(c, 2);
        if (title == null || images.isEmpty) return null;
        return _deck(title, images, url);
      case 'File':
        final kind = _str(c, 0), title = _str(c, 1), url = _str(c, 2), lines = _strings(c, 3);
        if (kind == null || title == null || url == null) return null;
        return _file(kind, title, url, lines);      case 'Image':
        final url = _str(c, 0), caption = _str(c, 1);
        if (url == null) return null;
        // a picture Sora drew fills a square and says nothing under it unless the reply names it
        if (url.startsWith('att:')) {
          final photo = _photo(url, height: null);
          if (caption == null) return photo;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [photo, Text(caption, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant))]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            _photo(url, height: 180),
            if (caption != null)
              Text(caption, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        );
      case 'Place':
        final name = _str(c, 0);
        if (name == null) return null;
        return _place(name, _str(c, 1), _str(c, 2), _str(c, 3), _str(c, 4));
      case 'Text':
        final s = _str(c, 0);
        if (s == null) return null;
        return Text(
          s,
          style: switch (_str(c, 1)) {
            'title' => t.textTheme.titleMedium,
            'muted' => t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            _ => t.textTheme.bodyMedium,
          },
        );
      case 'List':
        return Column(children: _kids(c, 0));
      case 'ListItem':
        final title = _str(c, 0);
        if (title == null) return null;
        final sub = _str(c, 1), trailing = _str(c, 2), icon = _icons[_str(c, 3)];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: icon == null ? null : Icon(icon, size: 20),
          title: Text(title),
          subtitle: sub == null ? null : Text(sub),
          trailing: trailing == null ? null : Text(trailing, style: t.textTheme.labelLarge),
        );
      case 'Table':
        final head = _strings(c, 0);
        final rows = [
          for (final r in _list(c, 1))
            if (r is OuList) [for (final x in r.items) _cell(context, x)],
        ];
        if (head.isEmpty) return null;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 40,
            columns: [for (final h in head) DataColumn(label: Text(h))],
            rows: [
              for (final r in rows)
                DataRow(cells: [for (var i = 0; i < head.length; i++) DataCell(Text(i < r.length ? r[i] : ''))]),
            ],
          ),
        );
      case 'Stat':
        final label = _str(c, 0), value = _str(c, 1), note = _str(c, 2);
        if (label == null || value == null) return null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            Text(value, style: t.textTheme.headlineSmall),
            if (note != null) Text(note, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        );
      case 'Progress':
        final label = _str(c, 0), value = _num(c, 1), note = _str(c, 2);
        if (label == null || value == null) return null;
        final over = value > 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: t.textTheme.bodyMedium)),
                if (note != null)
                  Text(note, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
            LinearProgressIndicator(
              value: value.clamp(0, 1).toDouble(),
              borderRadius: BorderRadius.circular(4),
              color: over ? t.colorScheme.error : null,
            ),
          ],
        );
      case 'BarChart' || 'LineChart' || 'PieChart':
        return _chart(c);
      case 'Button':
        final label = _str(c, 0);
        if (label == null) return null;
        return FilledButton.tonal(onPressed: () => _run(_arg(c, 1)), child: Text(label));
      case 'Buttons':
        return Wrap(spacing: 8, runSpacing: 8, children: _kids(c, 0));
      case 'Chips':
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in _strings(c, 0)) ActionChip(label: Text(o), onPressed: () => widget.onAction('send', o)),
          ],
        );
      case 'Form':
        final fields = _kids(c, 0), submit = _node(_arg(c, 1));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [...fields, ?submit]);
      case 'Input':
        final name = _str(c, 0), label = _str(c, 1);
        if (name == null || label == null) return null;
        return LabeledField(
          label: label,
          child: TextField(
            decoration: InputDecoration(hintText: _str(c, 2)),
            onChanged: (s) => _vars[name] = s,
          ),
        );
      case 'Select':
        final name = _str(c, 0), label = _str(c, 1), options = _strings(c, 2);
        if (name == null || label == null || options.isEmpty) return null;
        return LabeledField(
          label: label,
          child: DropdownMenu<String>(
            expandedInsets: EdgeInsets.zero,
            dropdownMenuEntries: [for (final o in options) DropdownMenuEntry(value: o, label: o)],
            onSelected: (o) => _vars[name] = o ?? '',
          ),
        );
    }
    return null;
  }

  /// A photo from the web (https only); nothing when it cannot load. A `#oleh=` fragment (Google Places) names the
  /// photo's author, shown on it: Google requires the credit whenever its photos are shown.
  /// [height] null: the picture keeps its 1:1 square (what Sora draws).
  Widget _photo(String url, {required double? height, double radius = 12}) {
    // a picture the account stores (specs/012): the reply names it `att:<id>`
    if (url.startsWith('att:')) return _storedPhoto(url, height: height, radius: radius);
    if (height == null || !url.startsWith('https://')) return const SizedBox.shrink();
    final hash = url.indexOf('#oleh=');
    final src = hash < 0 ? url : url.substring(0, hash);
    final author = hash < 0 ? null : Uri.decodeComponent(url.substring(hash + 6));
    final t = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: [
          // kept on disk: a reopened conversation shows its photos without downloading them again
          GestureDetector(
            onTap: () => _openWhole(widget.cacheImages ? CachedNetworkImageProvider(src) : NetworkImage(src)),
            child: widget.cacheImages
                ? CachedNetworkImage(
                    imageUrl: src,
                    height: height,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    memCacheHeight: (height * 3).round(),
                    errorWidget: (_, _, _) => _noPhoto(height),
                    // the photo's place stays while it downloads
                    placeholder: (_, _) => Container(height: height, color: t.colorScheme.surfaceContainerHighest),
                    fadeInDuration: const Duration(milliseconds: 200),
                  )
                : Image.network(
                    src,
                    height: height,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheHeight: (height * 3).round(),
                    errorBuilder: (_, _, _) => _noPhoto(height),
                  ),
          ),
          if (author != null)
            Positioned(
              left: 8,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    context.l10n.chatPhotoCredit(author),
                    style: t.textTheme.labelSmall?.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// A picture the account stores (`att:<id>`): its bytes come through the account API, cached once per run.
  /// `height` null keeps the picture's own [aspect] (1:1 for what Sora draws, 16:9 for a deck's cover), in the same
  /// place the shimmering placeholder was. `onTap` overrides opening the picture whole (a deck's cover opens the deck).
  Widget _storedPhoto(String src, {required double? height, required double radius, double aspect = 1, VoidCallback? onTap}) {
    // a bare attachment id (a deck's pages) means the same as 'att:<id>'
    final at = src.startsWith('att:') ? src : 'att:$src';
    final t = Theme.of(context);
    final square = height == null;
    final hold = square
        ? AspectRatio(
            aspectRatio: aspect,
            child: ColoredBox(color: t.colorScheme.surfaceContainerHighest),
          )
        : Container(height: height, color: t.colorScheme.surfaceContainerHighest);
    NotesRepository? repo;
    try {
      repo = context.read<NotesRepository>();
    } catch (_) {}
    if (repo == null) {
      return square ? AspectRatio(aspectRatio: aspect, child: _noPhoto(double.infinity)) : _noPhoto(height);
    }
    return FutureBuilder<Uint8List?>(
      future: repo.image(at),
      builder: (context, s) {
        final bytes = s.data;
        if (bytes == null) {
          if (s.connectionState != ConnectionState.done) return hold;
          return square ? AspectRatio(aspectRatio: aspect, child: _noPhoto(double.infinity)) : _noPhoto(height);
        }
        final picture = Image.memory(
          bytes,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          cacheHeight: (height == null ? 1080 : height * 3).round(),
        );
        final id = src.startsWith('att:') ? src.substring(4) : src;
        return GestureDetector(
          onTap: onTap ?? () => _openWhole(MemoryImage(bytes)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(
              children: [
                square ? AspectRatio(aspectRatio: aspect, child: picture) : picture,
                // a drawn picture can leave the chat at once: save it, or send it on
                if (square && aspect == 1)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        _pictureAction(TablerIcons.download, context.l10n.libraryDownload, () => savePicture(context, bytes, id)),
                        _pictureAction(TablerIcons.share, context.l10n.libraryShare, () => sharePicture(bytes, id)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A document, sheet or form Sora made: its product logo, its name, the first lines it wrote and the way to open it.
  Widget _file(String kind, String title, String url, List<String> lines) {
    final t = Theme.of(context);
    final link = url.startsWith('https://') ? url : null;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: link == null ? null : () => widget.onAction('url', link),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ToolIcon(id: kind, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                    for (final line in lines.take(3))
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              if (link != null) Padding(padding: const EdgeInsets.only(top: 2), child: Icon(TablerIcons.externalLink, size: 18, color: t.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
  /// A deck Sora made: its cover with the title over it, how many slides under it, and the file in Google Slides.
  Widget _deck(String title, List<String> images, String? url) {
    final t = Theme.of(context);
    final link = url != null && url.startsWith('https://') ? url : null;
    void open() => _openDeck(title, images, link);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                _storedPhoto(images.first, height: null, radius: 0, aspect: 16 / 9, onTap: open),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 28, 14, 10),
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.titleMedium?.copyWith(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.libraryDeckSlideCount(images.length),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  if (link != null)
                    IconButton(
                      tooltip: context.l10n.libraryOpenInSlides,
                      onPressed: () => widget.onAction('url', link),
                      icon: const Icon(TablerIcons.externalLink, size: 18),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The deck whole, over the chat: every page, swipeable, shareable, openable in Google Slides.
  void _openDeck(String title, List<String> images, String? url) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => DeckViewer(title: title, slides: images, url: url)),
  );

  /// A round translucent button on the picture (save, share).
  Widget _pictureAction(IconData icon, String tooltip, VoidCallback onTap) => Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Tooltip(
            message: tooltip,
            child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 18, color: Colors.white)),
          ),
        ),
      );

  /// The picture whole, over the chat; a tap anywhere closes it.
  void _openWhole(ImageProvider image) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (context) => GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        child: InteractiveViewer(child: Center(child: Image(image: image, fit: BoxFit.contain))),
      ),
    );
  }

  String _cell(BuildContext context, OuValue x) => switch (_v(x)) {
    OuStr(:final v) => _fill(v),
    OuNum(:final v) => '$v',
    OuBool(:final v) => v ? context.l10n.chatBoolYes : context.l10n.chatBoolNo,
    _ => '',
  };

  Widget? _chart(OuCall c) {
    final labels = _strings(c, 0), values = _nums(c, 1), title = _str(c, 2);
    final n = labels.length < values.length ? labels.length : values.length;
    if (n == 0) return null;
    final t = Theme.of(context);
    final colors = [
      t.colorScheme.primary,
      t.colorScheme.tertiary,
      t.colorScheme.secondary,
      t.colorScheme.error,
      t.colorScheme.outline,
    ];
    final small = t.textTheme.labelSmall;
    final Widget chart = switch (c.name) {
      'PieChart' => PieChart(
        PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: 36,
          sections: [
            for (var i = 0; i < n; i++)
              PieChartSectionData(
                value: values[i],
                color: colors[i % colors.length],
                title: labels[i],
                radius: 56,
                titleStyle: small,
              ),
          ],
        ),
      ),
      'LineChart' => LineChart(
        LineChartData(
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: _titles(labels, small),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), values[i])],
              color: colors[0],
              barWidth: 3,
              isCurved: true,
            ),
          ],
        ),
      ),
      _ => BarChart(
        BarChartData(
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: _titles(labels, small),
          barGroups: [
            for (var i = 0; i < n; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(toY: values[i], color: colors[0], width: 18, borderRadius: BorderRadius.circular(4)),
                ],
              ),
          ],
        ),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (title != null) Text(title, style: t.textTheme.titleSmall),
        SizedBox(height: 180, child: chart),
      ],
    );
  }

  static FlTitlesData _titles(List<String> labels, TextStyle? style) => FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: const AxisTitles(),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        getTitlesWidget: (v, _) {
          final i = v.toInt();
          return i >= 0 && i < labels.length && v == i
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(labels[i], style: style),
                )
              : const SizedBox.shrink();
        },
      ),
    ),
  );

  static const _icons = {
    'wallet': TablerIcons.wallet,
    'calendar': TablerIcons.calendarEvent,
    'check': TablerIcons.circleCheck,
    'note': TablerIcons.notes,
    'cart': TablerIcons.shoppingCart,
    'food': TablerIcons.toolsKitchen2,
    'car': TablerIcons.car,
    'home': TablerIcons.home,
    'star': TablerIcons.star,
    'clock': TablerIcons.clock,
    'map': TablerIcons.mapPin,
    'info': TablerIcons.infoCircle,
  };
}
