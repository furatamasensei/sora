import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/openui/openui_lang.dart';

void main() {
  test('statements, forward references and the root', () {
    final p = parseOpenUi('''
root = Card("Pengeluaran November", [total, chart])
total = Stat("Total", "Rp1.240.000", "naik 8%")
chart = BarChart(["Makan", "Transport"], [820000, 250000.5])
''');
    expect(p.root, 'root');
    final card = p.resolve(p.statements['root']!)! as OuCall;
    expect(card.name, 'Card');
    expect((card.args[0] as OuStr).v, 'Pengeluaran November');
    final kids = (card.args[1] as OuList).items.map(p.resolve).toList();
    expect((kids[0]! as OuCall).name, 'Stat');
    final chart = kids[1]! as OuCall;
    expect(((chart.args[1] as OuList).items[1] as OuNum).v, 250000.5);
  });

  test('actions, variables, maps, escapes, and a statement over several lines', () {
    final p = parseOpenUi('''
root = Form([amt], Button("Simpan", @ToAssistant("Anggaran \\"makan\\" jadi \$amt")))
amt = Input("amt", "Jumlah", null)
pick = Chips([
  "Makan & Minum",
  "Belanja"
])
cfg = {mode: "x", "n": 2}
''');
    final submit = (p.statements['root']! as OuCall).args[1] as OuCall;
    final act = submit.args[1] as OuCall;
    expect(act.action, isTrue);
    expect((act.args[0] as OuStr).v, r'Anggaran "makan" jadi $amt');
    expect((p.statements['amt']! as OuCall).args[2], isA<OuNull>());
    expect(((p.statements['pick']! as OuCall).args[0] as OuList).items, hasLength(2));
    expect((p.statements['cfg']! as OuMap).entries.keys, ['mode', 'n']);
  });

  test('while streaming, the unfinished statement and unknown names are simply missing', () {
    final p = parseOpenUi('root = Card("Ringkasan", [a, b])\na = Stat("Total", "Rp1')
      ..toString();
    expect(p.statements.keys, ['root'], reason: 'the open string is not a statement yet');
    final kids = ((p.statements['root']! as OuCall).args[1] as OuList).items.map(p.resolve);
    expect(kids, [null, null], reason: 'references not defined yet resolve to nothing');
    expect(parseOpenUi('root = Card("x", [').statements, isEmpty);
    expect(parseOpenUi('Ini teks biasa.\n```openui').root, isNull);
  });

  test('without root, the first component is drawn', () {
    expect(parseOpenUi('note = "x"\nmain = Text("Halo")').root, 'main');
  });
}
