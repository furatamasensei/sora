import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/todo/data/todo_item.dart';

void main() {
  test('attachments round-trip as `att`: a file and a link', () {
    final json = {
      'text': 'bayar',
      'att': [
        {'id': 'a1', 'name': 'struk.jpg', 'mime': 'image/jpeg'},
        {'url': 'https://x.id/a', 'name': 'artikel'},
      ],
    };
    final item = TodoItem.fromJson(json);
    expect(item.attachments, hasLength(2));
    expect(item.attachments[0].isLink, isFalse);
    expect(item.attachments[1].isLink, isTrue);
    expect(item.toJson(), json);
  });

  test('an item with only attachments is written as a map, not plain text', () {
    const item = TodoItem('a', attachments: [TodoAttachment(url: 'https://x.id', name: 'x')]);
    expect(item.toJson(), {
      'text': 'a',
      'att': [
        {'url': 'https://x.id', 'name': 'x'},
      ],
    });
  });

  test('subtasks keep their attachments', () {
    final json = {
      'text': 'proyek',
      'sub': [
        {
          'text': 'desain',
          'att': [
            {'id': 'a9', 'name': 'mockup.png', 'mime': 'image/png'},
          ],
        },
      ],
    };
    expect(TodoItem.fromJson(json).toJson(), json);
  });

  test('itemAt finds a task or subtask by path; null when gone', () {
    const items = [
      TodoItem('a', children: [TodoItem('b')]),
      TodoItem('c'),
    ];
    expect(itemAt(items, ['c'])?.text, 'c');
    expect(itemAt(items, ['a', 'b'])?.text, 'b');
    expect(itemAt(items, ['a', 'x']), isNull);
    expect(itemAt(items, ['z']), isNull);
    expect(itemAt(items, []), isNull);
  });

  test('an optional description round-trips as `desc`; without one the item stays plain text', () {
    final json = {'text': 'bayar', 'desc': 'pakai rekening BCA'};
    expect(TodoItem.fromJson(json).desc, 'pakai rekening BCA');
    expect(TodoItem.fromJson(json).toJson(), json);
    expect(const TodoItem('bayar').toJson(), 'bayar');
  });

  test('links in a description: http(s) only, trailing punctuation dropped, each once', () {
    expect(linksIn('cek https://x.id/a?b=1, lalu http://b.co. Lagi: https://x.id/a?b=1 dan ftp://no'), [
      Uri.parse('https://x.id/a?b=1'),
      Uri.parse('http://b.co'),
    ]);
    expect(linksIn('tanpa link'), isEmpty);
    expect(linksIn('(lihat https://x.id/p)'), [Uri.parse('https://x.id/p')]);
  });

  test('a list\'s meta carries a description and attachments too', () {
    final json = {
      'desc': 'belanja bulanan',
      'att': [
        {'id': 'f1', 'name': 'struk.jpg', 'mime': 'image/jpeg'},
      ],
    };
    final m = TodoMeta.fromJson(json);
    expect((m.desc, m.attachments.single.name, m.isEmpty), ('belanja bulanan', 'struk.jpg', false));
    expect(m.toJson(), json);
    expect(m.copyWith(desc: '').copyWith(attachments: const []).isEmpty, isTrue);
  });

  test('gcal_id and gcal_hash round-trip on tasks and subtasks, omitted when null', () {
    final json = {
      'text': 'bayar listrik',
      'due': '2026-12-03T09:00',
      'gcal_id': 'td_123',
      'gcal_hash': 'abcdef1234567890',
      'sub': [
        {
          'text': 'ambil token',
          'due': '2026-12-03',
          'gcal_id': 'td_456',
          'gcal_hash': '0987654321fedcba',
        },
      ],
    };
    final item = TodoItem.fromJson(json);
    expect(item.gcalId, 'td_123');
    expect(item.gcalHash, 'abcdef1234567890');
    expect(item.children.single.gcalId, 'td_456');
    expect(item.children.single.gcalHash, '0987654321fedcba');
    expect(item.toJson(), json);

    // Toggling done preserves gcalId & gcalHash
    final toggled = item.copyWith(done: true);
    expect(toggled.gcalId, 'td_123');
    expect(toggled.gcalHash, 'abcdef1234567890');

    // Plain-string compaction when gcalId and gcalHash are null
    expect(const TodoItem('beli susu').toJson(), 'beli susu');
    expect(const TodoItem('beli susu', gcalId: 'td_1').toJson(), {
      'text': 'beli susu',
      'gcal_id': 'td_1',
    });
  });
}
