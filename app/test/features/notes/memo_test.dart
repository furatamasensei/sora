import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/notes/data/memo.dart';

void main() {
  test('a folder round-trips without a body', () {
    final j = {'title': 'K', 'folder': true, 'in': 'f0', 'updated': 3};
    final m = Memo.fromJson(j);
    expect(m.folder, isTrue);
    expect(m.inFolder, 'f0');
    expect(m.toJson(), j);
  });

  test('a top-level note writes no in or folder', () {
    expect(const Memo(body: 'x', updated: 1).toJson(), {'body': 'x', 'updated': 1});
  });

  test('copyWith keeps the folder, and can clear it', () {
    const m = Memo(body: 'x', inFolder: 'f1');
    expect(m.copyWith(title: 't').inFolder, 'f1');
    expect(m.copyWith(inFolder: () => null).inFolder, isNull);
    expect(m.copyWith(inFolder: () => 'f2'), isNot(m));
  });

  test('a folder colour round-trips, and can be cleared', () {
    final j = {'title': 'K', 'folder': true, 'color': '#E57373', 'updated': 3};
    expect(Memo.fromJson(j).toJson(), j);
    expect(Memo.fromJson(j).copyWith(color: () => null).toJson(), {'title': 'K', 'folder': true, 'updated': 3});
    expect(Memo.fromJson(j).copyWith(title: 'x').color, '#E57373');
  });
}
