import 'dart:convert';
import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/glasses/bloc/pairing_cubit.dart';
import 'package:sora/features/glasses/data/glasses_repository.dart';

import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/core/network/api_client.dart';

import '../../support/recording_analytics.dart';

import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/glasses/view/pairing_page.dart';
import 'package:sora/ui/voice/voice_ring.dart';

class _Feed extends PairFeed {
  @override
  final scan = ValueNotifier<(int, int, Uint8List)?>(null);
  @override
  final pairStatus = ValueNotifier<(String, String)?>(null);
}

class MockEngine extends Mock implements Engine {}

class MockGlasses extends Mock implements GlassesRepository {}

/// An engine with nothing going on, and the given pairing feed.
MockEngine mockEngine({PairFeed? feed}) {
  final e = MockEngine();
  when(() => e.pairFeed).thenReturn(feed ?? _Feed());
  when(() => e.view).thenReturn(null);
  when(() => e.ringState).thenReturn(VoiceRingState.idle);
  when(() => e.devices).thenReturn(const []);
  when(() => e.capabilities).thenReturn(const []);
  when(() => e.blocked).thenReturn('');
  when(() => e.glassesListening).thenReturn(false);
  when(() => e.showHeard).thenReturn(false);
  when(() => e.speaking).thenReturn(false);
  when(() => e.linkText).thenReturn('');
  return e;
}

Future<(Offset, Offset)> _layout(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<GlassesRepository>.value(value: MockGlasses()),
        RepositoryProvider<Analytics>.value(value: const NoAnalytics()),
      ],
      child: BlocProvider(
        create: (_) => EngineCubit(mockEngine()),
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: const PairingPage(),
        ),
      ),
    ),
  );
  return (t.getCenter(find.text('QR muncul di sini')), t.getCenter(find.text('Yang dilihat kacamata')));
}

void main() {
  // Same values as core's qr_roundtrip_odd_password: quotes, backslash and non-ASCII survive.
  test('pairing_payload_matches_core', () {
    expect(jsonDecode(pairingPayload('Rumah 5G', 'a"b\\c é', 'K7Q2')), {'s': 'Rumah 5G', 'p': 'a"b\\c é', 'c': 'K7Q2'});
  });

  testWidgets('pairing_wide_side_by_side', (t) async {
    final (qr, cam) = await _layout(t, const Size(1000, 700));
    expect(cam.dx, greaterThan(qr.dx)); // the camera view beside the QR
    expect(t.takeException(), isNull);
  });

  testWidgets('pairing_narrow_stacked', (t) async {
    final (qr, cam) = await _layout(t, const Size(400, 800));
    expect(cam.dy, greaterThan(qr.dy)); // the camera view under the QR
    expect(t.takeException(), isNull);
  });

  group('PairingCubit', () {
    late MockGlasses repo;
    late List<List<PairedGlasses>> lists;
    setUp(() {
      repo = MockGlasses();
      lists = [
        [const PairedGlasses('A', 1)],
      ];
      when(repo.pairCode).thenAnswer((_) async => (code: 'K7Q2', expiresIn: const Duration(minutes: 10)));
      when(repo.devices).thenAnswer((_) async => lists.length > 1 ? lists.removeAt(0) : lists.first);
    });

    blocTest<PairingCubit, PairingState>(
      'a code shows as a QR; glasses paired after it close the page',
      build: () => PairingCubit(repo, pollEvery: const Duration(milliseconds: 10)),
      act: (c) async {
        await c.makeCode(' Rumah ', 'pw');
        lists.add([const PairedGlasses('A', 1), const PairedGlasses('B', 9)]);
        lists.removeAt(0);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      expect: () => [
        const PairingState(busy: true),
        PairingState(payload: pairingPayload('Rumah', 'pw', 'K7Q2')),
        PairingState(payload: pairingPayload('Rumah', 'pw', 'K7Q2'), paired: true),
      ],
    );

    test('a pairing reaches analytics', () async {
      final seen = RecordingAnalytics();
      final c = PairingCubit(repo, pollEvery: const Duration(milliseconds: 10), analytics: seen);
      await c.makeCode('Rumah', 'pw');
      lists.add([const PairedGlasses('A', 1), const PairedGlasses('B', 9)]);
      lists.removeAt(0);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(seen.events, ['glasses_paired']);
      expect(seen.users, {'glasses': 'yes'});
      await c.close();
    });

    blocTest<PairingCubit, PairingState>(
      'a refused code shows the server message',
      build: () {
        when(repo.pairCode).thenThrow(const GlassesFailure(ApiResponse(503, {})));
        return PairingCubit(repo);
      },
      act: (c) => c.makeCode('x', 'y'),
      expect: () => [const PairingState(busy: true), const PairingState(failure: ApiResponse(503, {}))],
    );
  });
}
