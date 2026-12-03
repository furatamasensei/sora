import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/data/chat_sse.dart';

void main() {
  test('a body of frames becomes the events it carries, in order', () {
    const body = 'data: {"kind":"start","id":1}\n\n'
        'data: {"kind":"activity","id":1,"text":"activity.lists"}\n\n'
        'data: {"kind":"part","id":1,"text":"Dua to-do."}\n\n'
        'data: {"kind":"done","id":1,"text":"Dua to-do."}\n\n';
    final events = sseEvents(body);
    expect(events.map((e) => e.kind), ['start', 'activity', 'part', 'done']);
    expect(events[1].text, 'activity.lists');
    expect(events.last.text, 'Dua to-do.');
    expect(events.every((e) => e.id == 1), isTrue);
  });

  test('comments, blank lines and a broken frame change nothing', () {
    const body = ': keep-alive\n\n'
        'data: {"kind":"part","id":1,"text":"halo"}\n\n'
        'data: {not json}\n\n'
        'data: \n\n'
        'data: {"kind":"done","id":1,"text":"halo","session":"s1"}\n\n';
    final events = sseEvents(body);
    expect(events.map((e) => e.kind), ['part', 'done']);
    expect(events.last.session, 's1');
  });

  test('a proxy that ends its lines with \\r\\n still yields the events', () {
    const body = 'data: {"kind":"done","id":1,"text":"halo"}\r\n\r\n';
    expect(sseEvents(body).single.text, 'halo');
  });

  test('no frames means no events', () {
    expect(sseEvents(''), isEmpty);
    expect(sseEvents('<html>a proxy error page</html>'), isEmpty);
  });
}