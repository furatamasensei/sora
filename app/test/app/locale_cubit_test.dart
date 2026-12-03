import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/app/locale_cubit.dart';

void main() {
  late Map<String, String> saved;
  LocaleCubit open() =>
      LocaleCubit(read: () => saved['locale'], write: (code) => saved['locale'] = code);

  setUp(() => saved = {});

  test('nothing saved means the device language', () {
    expect(open().state, isNull);
  });

  test('a pick is saved and read back by the next launch', () {
    open().set('ja');
    expect(open().state, const Locale('ja'));
  });

  test('an unknown code is ignored', () {
    saved['locale'] = 'xx';
    expect(open().state, isNull);
    final cubit = open()..set('xx');
    expect(cubit.state, isNull);
    expect(saved['locale'], 'xx');
  });

  test('clearing picks the device language again', () {
    final cubit = open()..set('pt');
    cubit.set(null);
    expect(cubit.state, isNull);
    expect(open().state, isNull);
  });
}