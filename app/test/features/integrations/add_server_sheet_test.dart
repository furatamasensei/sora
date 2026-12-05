import 'package:sora/features/integrations/view/add_server_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'connectors_page_test.dart' show pumpConnectors;
import 'fakes.dart';

/// Opens the add-server sheet from the Connectors section.
Future<FakeConnectorsSource> openSheet(WidgetTester t, {double scale = 1}) async {
  final source = FakeConnectorsSource();
  await pumpConnectors(t, source: source, scale: scale);
  // the tile can be built in the list's cache while still below the screen; bring it fully into view before tapping
  final tile = find.text('Tambah server MCP');
  await t.scrollUntilVisible(tile, 300, scrollable: pluginsList);
  await t.ensureVisible(tile);
  await t.pumpAndSettle();
  await t.tap(tile);
  await t.pumpAndSettle();
  return source;
}

void main() {
  testWidgets('adding a server by address and name saves it and connects it', (t) async {
    final source = FakeConnectorsSource()
      ..addResult = connector(
        'custom_ab12',
        name: 'Serverku',
        group: 'custom',
        custom: true,
        url: 'https://mcp.contoh.dev',
      );
    // tall enough that the custom group is built once the sheet closes (the list is lazy)
    await pumpConnectors(t, source: source, size: const Size(360, 2400));
    await t.scrollUntilVisible(find.text('Tambah server MCP'), 300, scrollable: pluginsList);
    await t.tap(find.text('Tambah server MCP'));
    await t.pumpAndSettle();

    expect(find.text('Alamat server'), findsOneWidget);
    expect(find.text('Nama (opsional)'), findsOneWidget);
    expect(find.text('Tempel alamat server MCP milikmu. Alamatnya harus diawali https.'), findsOneWidget);

    await t.enterText(_field(0), 'https://mcp.contoh.dev');
    await t.enterText(_field(1), 'Serverku');
    await t.tap(find.widgetWithText(FilledButton, 'Tambah'));
    await t.pumpAndSettle();

    expect(source.calls, contains('addCustom https://mcp.contoh.dev'));
    expect(source.calls, contains('connect custom_ab12'));
    expect(find.text('Alamat server'), findsNothing, reason: 'the sheet closes on success');
    expect(find.text('Serverku'), findsOneWidget, reason: 'the new server is in the list');
    expect(t.takeException(), isNull);
  });

  testWidgets('a private address is refused with the reason under the fields and the sheet stays open', (t) async {
    final source = await openSheet(t);
    source.addError = 'private_address';

    await t.enterText(_field(0), 'https://127.0.0.1:3000/mcp');
    await t.tap(find.widgetWithText(FilledButton, 'Tambah'));
    await t.pumpAndSettle();

    expect(
      find.text('Alamat itu mengarah ke jaringan lokal atau privat, jadi Sora tidak bisa memakainya.'),
      findsOneWidget,
    );
    expect(find.text('Alamat server'), findsOneWidget, reason: 'nothing was saved, the form stays');
    expect(t.takeException(), isNull);
  });

  testWidgets('an empty address is not sent and says what to write', (t) async {
    final source = await openSheet(t);
    final before = source.calls.where((c) => c.startsWith('addCustom')).length;

    await t.tap(find.widgetWithText(FilledButton, 'Tambah'));
    await t.pumpAndSettle();

    expect(find.text('Alamatnya harus ditulis lengkap dan diawali https.'), findsOneWidget);
    expect(
      source.calls.where((c) => c.startsWith('addCustom')).length,
      before,
      reason: 'no request without an address',
    );
  });

  testWidgets('cancelling closes the sheet without adding anything', (t) async {
    final source = await openSheet(t);
    await t.enterText(_field(0), 'https://mcp.contoh.dev');

    await t.tap(find.widgetWithText(TextButton, 'Batal'));
    await t.pumpAndSettle();

    expect(find.text('Alamat server'), findsNothing);
    expect(source.calls.where((c) => c.startsWith('addCustom')), isEmpty);
  });

  testWidgets('the sheet fits a phone at large text', (t) async {
    await openSheet(t, scale: 1.6);
    expect(find.text('Alamat server'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

/// The sheet's own fields ([i]: 0 address, 1 name), not the page's search field behind it.
Finder _field(int i) => find.descendant(of: find.byType(AddServerSheet), matching: find.byType(TextField)).at(i);
