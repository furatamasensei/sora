import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/app/locale_cubit.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('locale_cubit');
    file = File('${dir.path}/locale');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('nothing saved means the device language', () {
    expect(LocaleCubit(file: file).state, isNull);
  });

  test('a pick is saved and read back by the next launch', () {
    LocaleCubit(file: file).set('ja');
    expect(LocaleCubit(file: file).state, const Locale('ja'));
  });

  test('an unknown code is ignored', () {
    file.writeAsStringSync('xx');
    expect(LocaleCubit(file: file).state, isNull);
    final cubit = LocaleCubit(file: file)..set('xx');
    expect(cubit.state, isNull);
    expect(file.readAsStringSync(), 'xx');
  });

  test('clearing picks the device language again', () {
    final cubit = LocaleCubit(file: file)..set('pt');
    cubit.set(null);
    expect(cubit.state, isNull);
    expect(LocaleCubit(file: file).state, isNull);
  });
}
